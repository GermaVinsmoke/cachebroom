//! Finds, measures and clears cache folders on Linux and Windows.
//!
//! The macOS app has the same logic in Swift. Both read `catalog.json` at the top of the
//! repository, so a new tool only has to be added once.

mod catalog;
mod cleaner;
mod file;
mod usage;

pub use catalog::{Catalog, Group, Item};
pub use cleaner::{Cleaner, Failure};
pub use file::{Platform, Safety};
pub use usage::disk_usage;
