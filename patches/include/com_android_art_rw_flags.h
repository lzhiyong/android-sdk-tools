#pragma once

// Hand-written replacement for the aconfig-generated header

// C API
static inline bool com_android_art_rw_flags_test_rw_flag() {
  return false;
}
static inline bool com_android_art_rw_flags_read_only_dynamic_code_load_ww_log() {
  return false;
}
static inline bool com_android_art_rw_flags_read_only_dynamic_code_load_throw_exception() {
  return false;
}

#ifdef __cplusplus
namespace com::android::art::rw::flags {
inline bool madvise_dex_using_profile() { return false; }
inline bool madvise_type_lookup_table() { return false; }
}  // namespace com::android::art::rw::flags
#endif
