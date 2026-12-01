#!/usr/bin/env python3
# Route the USB enumeration of adb/fastboot through libtermuxadb.
# Ported from scripts/patch-source.sh. Safe to run more than once.
# Nothing is written unless every required edit matches.
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / 'patches/termux'
ADB = ROOT / 'src/adb'
FASTBOOT = ROOT / 'src/core/fastboot'

files, errors, warnings = {}, [], []


def load(path):
    if path not in files:
        if not path.is_file():
            sys.exit('termux: no such file: {}'.format(path))
        files[path] = path.read_text()
    return files[path]


def edit(path, pattern, repl, required=True, count=0):
    text, n = re.subn(pattern, repl, load(path), count=count, flags=re.M)
    if n:
        files[path] = text
    else:
        (errors if required else warnings).append('{}: {}'.format(path.relative_to(ROOT), pattern))


def before(path, anchor, line):
    edit(path, r'^(.*{}.*)$'.format(re.escape(anchor)), lambda m: line + '\n' + m.group(1), count=1)


def after(path, anchor, line):
    edit(path, r'^(.*{}.*)$'.format(re.escape(anchor)), lambda m: m.group(1) + '\n' + line, count=1)


def done(path, marker):
    return marker in load(path)


INCLUDE = '#include "termux_adb.h"'

# adb/client/usb_linux.cpp
f = ADB / 'client/usb_linux.cpp'
if not done(f, INCLUDE):
    before(f, '#include "sysdeps.h"', INCLUDE)
    for old, new, required in (
            ('opendir(base.c_str()), closedir', 'termuxadb::opendir(base.c_str()), termuxadb::closedir', True),
            ('opendir(bus_name.c_str()), closedir', 'termuxadb::opendir(bus_name.c_str()), termuxadb::closedir', True),
            ('readdir(bus_dir.get())', 'termuxadb::readdir(bus_dir.get())', True),
            ('readdir(dev_dir.get())', 'termuxadb::readdir(dev_dir.get())', True),
            ('unix_open(dev_name,', 'termuxadb::unix_open(dev_name,', False),
            ('fd = unix_open(path, flags);', 'fd = termuxadb::unix_open(path, flags);', False),
            ('unix_open(usb->path,', 'termuxadb::unix_open(usb->path,', False),
            ('android::base::ReadFileToString(serial_path, &serial)',
             'termuxadb::ReadFileToString(serial_path, &serial)', False)):
        edit(f, re.escape(old), lambda m, new=new: new, required)
    edit(f, r'\bunix_close\(fd\)', 'termuxadb::unix_close(fd)', False)

# adb 36.x scans only once and then relies on netlink. The termux-usb fds arrive
# later, so keep scanning while the shim is enabled.
f = ADB / 'client/usb_linux.cpp'
if not done(f, 'termux: periodic scan'):
    code = '''#ifdef SDK_TERMUX_USB
    // termux: periodic scan
    if (const char* t = getenv("LIBUSB_TERMUX_IMPL"); t && *t && strcmp(t, "0") != 0) {
        while (true) {
            std::this_thread::sleep_for(std::chrono::seconds(1));
            scan_usb_devices(register_device);
        }
    }
#endif
'''
    edit(f, r'^(static void device_poll_thread\(\) \{(?:\n(?!\}).*)*?\n    adb_notify_device_scan_complete\(\);\n)',
         lambda m: m.group(1) + code, count=1)

# adb/client/main.cpp
f = ADB / 'client/main.cpp'
if not done(f, INCLUDE):
    after(f, '#include "commandline.h"', INCLUDE)
    after(f, 'setup_daemon_logging();', '        termuxadb::start();')
    before(f, 'return adb_commandline', '    if (termuxadb::sendfd()) { return 0; }')

# adb defaults to libusb, which bypasses usb_linux.cpp
f = ADB / 'client/transport_usb.cpp'
if not done(f, 'LIBUSB_TERMUX_IMPL'):
    pattern = (r'^(bool (?:is_libusb_enabled|should_use_libusb)\(\) \{(?:\n(?!\}).*)*?\n)'
               r'(    char\* env = getenv\("ADB_LIBUSB"\);)$')
    check = ('#ifdef SDK_TERMUX_USB\n'
             '    if (const char* t = getenv("LIBUSB_TERMUX_IMPL"); t && *t && strcmp(t, "0") != 0) enable = false;\n'
             '#endif\n')
    edit(f, pattern, lambda m: m.group(1) + check + m.group(2), count=1)

# fastboot main.cpp and fastboot.cpp
f = FASTBOOT / 'main.cpp'
if not done(f, INCLUDE):
    after(f, '#include "fastboot.h"', INCLUDE)
    after(f, 'int main(int argc, char* argv[]) {', '    if (termuxadb::sendfd()) { return 0; }')

f = FASTBOOT / 'fastboot.cpp'
if not done(f, INCLUDE):
    after(f, '#include "fastboot.h"', INCLUDE)
    after(f, 'int FastBootTool::Main(int argc, char* argv[]) {', '    termuxadb::start();')

# fastboot usb_linux.cpp: a /dev/bus/usb walk, used only when enabled
TERMUX_FUNC = '''static std::unique_ptr<usb_handle> find_usb_device_termux(const char* base, ifc_match_func callback)
{
    std::unique_ptr<usb_handle> usb;
    char desc[1024];
    int n, in, out, ifc, cfg, alt_ifc;
    struct dirent* de;
    int fd;
    int writable;

    // termux: walk /dev/bus/usb/<bus>/<dev> via the shims (sysfs is unusable in
    // Termux without root).
    std::unique_ptr<DIR, int(*)(DIR*)> busdir(termuxadb::opendir(base), termuxadb::closedir);
    if (busdir == nullptr) return usb;

    while ((de = termuxadb::readdir(busdir.get())) && (usb == nullptr)) {
        if (badname(de->d_name)) continue;

        std::string bus_name = std::string(base) + "/" + de->d_name;
        std::unique_ptr<DIR, int(*)(DIR*)> devdir(termuxadb::opendir(bus_name.c_str()), termuxadb::closedir);
        if (devdir == nullptr) continue;

        struct dirent* de2;
        while ((de2 = termuxadb::readdir(devdir.get())) && (usb == nullptr)) {
            if (badname(de2->d_name)) continue;

            std::string dev_name = bus_name + "/" + de2->d_name;

            writable = 1;
            if ((fd = termuxadb::unix_open(dev_name.c_str(), O_RDWR)) < 0) {
                writable = 0;
                if ((fd = termuxadb::unix_open(dev_name.c_str(), O_RDONLY)) < 0) {
                    continue;
                }
            }

            n = read(fd, desc, sizeof(desc));

            if (filter_usb_device(de2->d_name, desc, n, writable, callback,
                                  &in, &out, &ifc, &cfg, &alt_ifc) == 0) {
                usb.reset(new usb_handle());
                strcpy(usb->fname, dev_name.c_str());
                usb->ep_in = in;
                usb->ep_out = out;
                usb->desc = fd;

                n = ioctl(fd, USBDEVFS_CLAIMINTERFACE, &ifc);
                if (n != 0) {
                    termuxadb::unix_close(fd);
                    usb.reset();
                    continue;
                }
                // Skip the sysfs bConfigurationValue recheck: de2->d_name is the
                // /dev devnum here, not a sysfs node.
                if (alt_ifc != 0) {
                    struct usbdevfs_setinterface set_ifc = {
                        .interface = (unsigned int)ifc,
                        .altsetting = (unsigned int)alt_ifc,
                    };
                    n = ioctl(fd, USBDEVFS_SETINTERFACE, &set_ifc);
                    if (n != 0) {
                        termuxadb::unix_close(fd);
                        usb.reset();
                        continue;
                    }
                }
            } else {
                termuxadb::unix_close(fd);
            }
        }
    }

    return usb;
}'''

f = FASTBOOT / 'usb_linux.cpp'
if not done(f, 'find_usb_device_termux'):
    after(f, '#include "usb.h"', INCLUDE)
    content = files[f]
    func = TERMUX_FUNC
    # older filter_usb_device() has no cfg/alt_ifc out-parameters
    fdef = content.find('static int filter_usb_device(')
    if fdef != -1 and 'alt' not in content[fdef:content.find(')', fdef)]:
        func = func.replace('int n, in, out, ifc, cfg, alt_ifc;', 'int n, in, out, ifc;')
        func = func.replace('&in, &out, &ifc, &cfg, &alt_ifc) == 0) {', '&in, &out, &ifc) == 0) {')
        a = func.index('                // Skip the sysfs bConfigurationValue recheck')
        b = func.index('            } else {')
        func = func[:a] + func[b:]
    sig = 'static std::unique_ptr<usb_handle> find_usb_device(const char* base, ifc_match_func callback)'
    call = 'find_usb_device("/sys/bus/usb/devices", callback)'
    if sig in content and call in content:
        # replace the call first, then insert the function
        content = content.replace(call,
            'termuxadb::enabled()\n        ? find_usb_device_termux("/dev/bus/usb", callback)\n'
            '        : ' + call, 1)
        files[f] = content.replace(sig, func + '\n\n' + sig, 1)
    else:
        errors.append('{}: find_usb_device signature or call not found'.format(f.relative_to(ROOT)))

# Upgrades, also applied to sources patched by an earlier version of this script.
# 1. start the scanner for "nodaemon" too: move it out of if (is_daemon)
f = ADB / 'client/main.cpp'
old = '        termuxadb::start();\n    }\n'
if old in load(f):
    files[f] = files[f].replace(old, '    }\n    termuxadb::start();\n', 1)

# 2. without a device /dev/bus/usb is not readable: skip the scan instead of
#    logging a warning every second
f = ADB / 'client/usb_linux.cpp'
old = '            scan_usb_devices(register_device);\n        }\n    }\n#endif\n'
new = ('            if (DIR* dir = termuxadb::opendir("/dev/bus/usb")) {\n'
       '                termuxadb::closedir(dir);\n'
       '                scan_usb_devices(register_device);\n'
       '            }\n'
       '        }\n    }\n#endif\n')
if old in load(f):
    files[f] = files[f].replace(old, new, 1)

for w in warnings:
    print('termux: warning, no match: ' + w)
if errors:
    sys.exit('termux: nothing written, no match for:\n  ' + '\n  '.join(errors))

for path, text in files.items():
    if path.read_text() != text:
        path.write_text(text)
        print('termux: patched {}'.format(path.relative_to(ROOT)))

(ADB / 'client/termux_adb.h').write_text((HERE / 'termux_adb.h').read_text())
(FASTBOOT / 'termux_adb.h').write_text((HERE / 'termux_fastboot.h').read_text())
print('termux: done')
