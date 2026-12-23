//! One module per provider. To add one, write a module with a `PROVIDER`, list it in `PROVIDERS`,
//! and add the matching entry in `Providers.swift`.
mod antigravity;
mod claude;
mod codex;
mod devin;
mod opencode;

use crate::cli::{Cli, Result};
use chrono::DateTime;
use serde_json::Value;

/// In the same order as `Provider.all` in `Providers.swift`.
pub const PROVIDERS: &[Provider] = &[
    codex::PROVIDER,
    claude::PROVIDER,
    opencode::PROVIDER,
    antigravity::PROVIDER,
    devin::PROVIDER,
];

pub struct Provider {
    /// Must match `id` in `Providers.swift`.
    pub id: &'static str,
    /// Must match `binary` in `Providers.swift`.
    pub binary: &'static str,
    /// Asks the CLI for its quotas. Order and invalid percentages do not matter here.
    fetch: fn(&Cli) -> Result<Vec<Meter>>,
}

impl Provider {
    pub fn find(id: &str) -> Option<&'static Self> {
        PROVIDERS.iter().find(|p| p.id == id)
    }
    /// Valid meters in display order.
    pub fn meters(&self, cli: &Cli) -> Result<Vec<Meter>> {
        Ok(tidy((self.fetch)(cli)?))
    }
}

/// Drops missing or out-of-range percentages and sorts by window.
fn tidy(mut meters: Vec<Meter>) -> Vec<Meter> {
    meters.retain(|m| m.left.is_some_and(|left| (0.0..=100.0).contains(&left)));
    meters.sort_by_key(|m| m.window);
    meters
}

/// Declared in display order. Must match `Window` in `Providers.swift`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Window {
    FiveHour,
    Daily,
    Weekly,
    Monthly,
}
impl Window {
    pub fn label(self) -> &'static str {
        match self {
            Self::FiveHour => "5h",
            Self::Daily => "Daily",
            Self::Weekly => "Weekly",
            Self::Monthly => "Monthly",
        }
    }
}

pub struct Meter {
    pub group: String,
    pub window: Window,
    /// Percent remaining, if the CLI reported it.
    pub left: Option<f64>,
    /// Unix time in seconds.
    pub reset: Option<i64>,
}

fn iso(value: &Value) -> Option<i64> {
    let time = DateTime::parse_from_rfc3339(value.as_str()?).ok()?;
    Some(time.timestamp())
}
fn remaining(used: &Value) -> Option<f64> {
    used.as_f64().map(|used| 100. - used)
}
fn items(value: &Value) -> impl Iterator<Item = &Value> {
    value.as_array().into_iter().flatten()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn swift_and_rust_tables_match() {
        let swift = include_str!("../../Providers.swift");
        let field = |name: &str| -> Vec<&str> {
            let prefix = format!("{name}: \"");
            swift
                .lines()
                .filter_map(|line| line.trim().strip_prefix(&prefix)?.split('"').next())
                .collect()
        };
        let rust = |get: fn(&Provider) -> &'static str| PROVIDERS.iter().map(get).collect();
        let (ids, binaries): (Vec<&str>, Vec<&str>) = (rust(|p| p.id), rust(|p| p.binary));
        assert_eq!(field("id"), ids);
        assert_eq!(field("binary"), binaries);
        let windows: Vec<&str> = swift
            .lines()
            .filter_map(|line| line.trim().strip_prefix("case ")?.split('"').nth(1))
            .collect();
        let labels = [
            Window::FiveHour,
            Window::Daily,
            Window::Weekly,
            Window::Monthly,
        ]
        .map(Window::label);
        assert_eq!(windows, labels);
    }
}
