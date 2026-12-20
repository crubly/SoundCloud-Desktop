//! Native (SwiftUI) shell entry: C ABI + command table.

mod dispatch;
pub mod ffi;
pub(crate) mod debug_rpc;
pub(crate) use debug_rpc::publish as debug_publish;
