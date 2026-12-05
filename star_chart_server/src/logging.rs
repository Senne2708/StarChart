use tracing_appender::{
    non_blocking::WorkerGuard,
    rolling::{RollingFileAppender, Rotation},
};
use tracing_subscriber::{EnvFilter, fmt, layer::SubscriberExt, util::SubscriberInitExt};

use crate::config::env_flag;

/// Debug builds log to the terminal. Release builds log to daily files in `logs/`,
/// or to stdout with `LOG_TO_STDOUT=true` (e.g. on Fly.io, where `fly logs` shows
/// whatever the server prints). `RUST_LOG` overrides the level in all of them.
pub fn init_tracing() -> Option<WorkerGuard> {
    let default_filter = if cfg!(debug_assertions) {
        "debug,tower_http=debug,axum=trace"
    } else {
        "info,tower_http=info"
    };
    let env_filter =
        EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new(default_filter));
    let registry = tracing_subscriber::registry().with(env_filter);

    if cfg!(debug_assertions) {
        registry
            .with(fmt::layer().with_writer(std::io::stdout).with_target(true))
            .init();
        None
    } else if env_flag("LOG_TO_STDOUT") {
        registry
            .with(fmt::layer().with_writer(std::io::stdout).with_ansi(false))
            .init();
        None
    } else {
        // Only save logs from the last week
        let file_appender = RollingFileAppender::builder()
            .rotation(Rotation::DAILY)
            .filename_prefix("app.log")
            .max_log_files(7)
            .build("logs")
            .expect("failed to create log file appender");

        let (non_blocking_file, guard) = tracing_appender::non_blocking(file_appender);

        registry
            .with(fmt::layer().with_writer(non_blocking_file).with_ansi(false))
            .init();
        Some(guard)
    }
}
