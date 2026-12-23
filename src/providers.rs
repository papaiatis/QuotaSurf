//! Everything the collector knows about each provider. To add one, add an entry to `PROVIDERS`
//! with a parser, and the matching entry in `Providers.swift`.
use chrono::DateTime;
use serde_json::Value;

/// How the collector asks a CLI for its usage.
#[derive(Clone, Copy)]
pub enum Protocol {
    /// The command prints one JSON document.
    Json,
    /// Claude Code's `stream-json` control request.
    ClaudeStream,
    /// Codex app-server JSON-RPC.
    CodexRpc,
    /// Devin's terminal UI, see `devin.rs`.
    DevinTerminal,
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

pub struct Provider {
    /// Must match `id` in `Providers.swift`.
    pub id: &'static str,
    /// Must match `binary` in `Providers.swift`.
    pub binary: &'static str,
    args: &'static [&'static str],
    protocol: Protocol,
    parse: fn(&Value) -> Vec<Meter>,
}

pub const PROVIDERS: &[Provider] = &[
    Provider {
        id: "Codex",
        binary: "codex",
        args: &["app-server"],
        protocol: Protocol::CodexRpc,
        parse: codex,
    },
    Provider {
        id: "Claude",
        binary: "claude",
        args: &[
            "-p",
            "--verbose",
            "--no-session-persistence",
            "--input-format",
            "stream-json",
            "--output-format",
            "stream-json",
            "--settings",
            r#"{"disableAllHooks":true}"#,
        ],
        protocol: Protocol::ClaudeStream,
        parse: claude,
    },
    Provider {
        id: "OpenCode",
        binary: "opencode",
        args: &["api", "get", "/api/experimental/usage/limits"],
        protocol: Protocol::Json,
        parse: opencode,
    },
    Provider {
        id: "Antigravity",
        binary: "agy",
        args: &["usage", "--json"],
        protocol: Protocol::Json,
        parse: antigravity,
    },
    Provider {
        id: "Devin",
        binary: "devin",
        args: &[
            "--process-model",
            "in-process",
            // The working folder is a new, empty one.
            "--respect-workspace-trust",
            "false",
        ],
        protocol: Protocol::DevinTerminal,
        parse: devin,
    },
];

impl Provider {
    pub fn find(id: &str) -> Option<&'static Self> {
        PROVIDERS.iter().find(|p| p.id == id)
    }
    pub fn args(&self) -> &'static [&'static str] {
        self.args
    }
    pub fn protocol(&self) -> Protocol {
        self.protocol
    }
    /// Valid meters in display order. Missing or out-of-range percentages are dropped.
    pub fn meters(&self, usage: &Value) -> Vec<Meter> {
        let mut meters = (self.parse)(usage);
        meters.retain(|m| m.left.is_some_and(|left| (0.0..=100.0).contains(&left)));
        meters.sort_by_key(|m| m.window);
        meters
    }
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

fn codex(v: &Value) -> Vec<Meter> {
    ["primary", "secondary"]
        .into_iter()
        .filter_map(|key| {
            let w = &v[key];
            Some(Meter {
                group: String::new(),
                window: match w["windowDurationMins"].as_i64()? {
                    300 => Window::FiveHour,
                    10080 => Window::Weekly,
                    _ => return None,
                },
                left: remaining(&w["usedPercent"]),
                reset: w["resetsAt"].as_i64(),
            })
        })
        .collect()
}

fn claude(v: &Value) -> Vec<Meter> {
    [
        ("five_hour", Window::FiveHour),
        ("seven_day", Window::Weekly),
    ]
    .into_iter()
    .map(|(key, window)| {
        let w = &v[key];
        Meter {
            group: String::new(),
            window,
            left: remaining(&w["utilization_precise"]).or_else(|| remaining(&w["utilization"])),
            reset: iso(&w["resets_at"]),
        }
    })
    .collect()
}

fn opencode(v: &Value) -> Vec<Meter> {
    [
        ("rolling", Window::FiveHour),
        ("weekly", Window::Weekly),
        ("monthly", Window::Monthly),
    ]
    .into_iter()
    .map(|(key, window)| {
        let w = &v["data"]["go"][key];
        // OpenCode reports a moving "now + 5h" even before the first request.
        let idle = window == Window::FiveHour && w["percent"].as_f64() == Some(0.);
        Meter {
            group: String::new(),
            window,
            left: remaining(&w["percent"]),
            reset: w["resetsAt"].as_i64().filter(|_| !idle).map(|t| t / 1000),
        }
    })
    .collect()
}

fn antigravity(v: &Value) -> Vec<Meter> {
    items(&v["command"]["data"]["groups"])
        .flat_map(|group| {
            items(&group["buckets"]).filter_map(|w| {
                Some(Meter {
                    group: group["name"].as_str().unwrap_or("Models").into(),
                    window: match w["window"].as_str()? {
                        "5h" => Window::FiveHour,
                        "weekly" => Window::Weekly,
                        _ => return None,
                    },
                    left: w["remaining_fraction"].as_f64().map(|p| 100. * p),
                    reset: iso(&w["reset_time"]),
                })
            })
        })
        .collect()
}

fn devin(v: &Value) -> Vec<Meter> {
    [Window::Daily, Window::Weekly]
        .into_iter()
        .map(|window| {
            let w = &v[window.label()];
            Meter {
                group: String::new(),
                window,
                left: remaining(&w["usedPercent"]),
                reset: w["resetsAt"].as_i64(),
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn meters(id: &str, usage: Value) -> Vec<Meter> {
        Provider::find(id).unwrap().meters(&usage)
    }

    #[test]
    fn swift_and_rust_tables_match() {
        let swift = include_str!("../Providers.swift");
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
    #[test]
    fn codex_windows_are_identified_by_duration() {
        let rows = meters(
            "Codex",
            json!({"primary":{"usedPercent":90,"windowDurationMins":10080},"secondary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":1700000000}}),
        );
        assert_eq!(rows[0].window, Window::FiveHour);
        assert_eq!(rows[0].left, Some(0.));
        assert_eq!(rows[0].reset, Some(1700000000));
        assert_eq!(rows[1].window, Window::Weekly);
    }
    #[test]
    fn claude_prefers_precise_usage_and_skips_missing_windows() {
        let rows = meters(
            "Claude",
            json!({"seven_day":{"utilization":96,"utilization_precise":95.3,"resets_at":"2023-11-14T22:13:20Z"},"five_hour":null}),
        );
        assert_eq!(rows.len(), 1);
        assert!((rows[0].left.unwrap() - 4.7).abs() < 0.001);
        assert_eq!(rows[0].reset, Some(1700000000));
        let rows = meters("Claude", json!({"five_hour":{"utilization":40}}));
        assert_eq!(rows[0].left, Some(60.));
    }
    #[test]
    fn opencode_idle_or_missing_windows_have_no_invented_reset() {
        let rows = meters(
            "OpenCode",
            json!({"data":{"go":{"rolling":{"percent":0,"resetsAt":1700000000000_i64},"weekly":{"percent":20,"resetsAt":1700000000000_i64}}}}),
        );
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].reset, None);
        assert_eq!(rows[1].reset, Some(1700000000));
    }
    #[test]
    fn devin_has_daily_and_weekly_windows() {
        let rows = meters(
            "Devin",
            json!({"Weekly":{"usedPercent":40,"resetsAt":1700000000},"Daily":{"usedPercent":0,"resetsAt":null}}),
        );
        assert_eq!((rows[0].window, rows[0].left), (Window::Daily, Some(100.)));
        assert_eq!((rows[1].window, rows[1].left), (Window::Weekly, Some(60.)));
        assert_eq!(rows[1].reset, Some(1700000000));
        assert!(meters("Devin", json!({})).is_empty());
    }
    #[test]
    fn antigravity_keeps_groups_and_drops_invalid_values() {
        let rows = meters(
            "Antigravity",
            json!({"command":{"data":{"groups":[{"name":"Gemini","buckets":[{"window":"weekly","remaining_fraction":2},{"window":"5h","remaining_fraction":0.32}]},{"buckets":[{"window":"daily","remaining_fraction":1},{"window":"weekly","remaining_fraction":0.5}]}]}}}),
        );
        assert_eq!(rows.len(), 2);
        assert_eq!(
            (rows[0].group.as_str(), rows[0].left),
            ("Gemini", Some(32.))
        );
        assert_eq!(
            (rows[1].group.as_str(), rows[1].left),
            ("Models", Some(50.))
        );
    }
}
