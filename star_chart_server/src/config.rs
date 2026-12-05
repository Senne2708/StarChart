//! Settings read from environment variables at startup. The secrets (`JWT_SECRET`,
//! `ADMIN_PASSWORD`) are read where they're used.

use std::env::{self, VarError};

/// Localhost only, for running behind a reverse proxy on the same machine
const DEFAULT_BIND_ADDR: &str = "127.0.0.1:3000";

/// The address to listen on, from `BIND_ADDR`, e.g. `0.0.0.0:8080` on Fly.io
pub fn bind_addr() -> String {
    match env::var("BIND_ADDR") {
        Ok(addr) if !addr.trim().is_empty() => addr.trim().to_string(),
        _ => DEFAULT_BIND_ADDR.to_string(),
    }
}

/// Reads a true/false environment variable. Unset or empty means false. Any other
/// value than true/false, yes/no or 1/0 stops the server, so a typo can't quietly
/// leave a setting off.
pub fn env_flag(name: &str) -> bool {
    let value = match env::var(name) {
        Ok(value) => value,
        Err(VarError::NotPresent) => return false,
        Err(VarError::NotUnicode(_)) => panic!("{name} must be true or false"),
    };
    parse_flag(&value).unwrap_or_else(|| panic!("{name} must be true or false, not {value:?}"))
}

fn parse_flag(value: &str) -> Option<bool> {
    match value.trim().to_ascii_lowercase().as_str() {
        "true" | "yes" | "1" => Some(true),
        "false" | "no" | "0" | "" => Some(false),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::parse_flag;

    #[test]
    fn reads_true_and_false() {
        for value in ["true", "TRUE", " yes ", "1"] {
            assert_eq!(parse_flag(value), Some(true), "{value:?}");
        }
        for value in ["false", "No", "0", ""] {
            assert_eq!(parse_flag(value), Some(false), "{value:?}");
        }
    }

    #[test]
    fn refuses_anything_else() {
        assert_eq!(parse_flag("ture"), None);
        assert_eq!(parse_flag("on"), None);
    }
}
