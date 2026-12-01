// Referencing the crates keeps their #[no_mangle] symbols in the staticlib.
// The names are the [lib] names, not the package names.
extern crate zeroconf;

#[cfg(feature = "termux")]
extern crate termuxadb;
