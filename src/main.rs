use chrono::DateTime;
use serde_json::{Value, json};
use std::{
    env,
    io::{BufRead, BufReader, Write},
    process::{Command, Stdio},
    thread,
    time::Duration,
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn read_provider(provider: &str, executable: Option<String>) -> Result<Value> {
    let (bin, args): (&str, &[&str]) = match provider {
        "Codex" => ("codex", &["app-server"]),
        "Claude" => (
            "claude",
            &[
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
        ),
        "OpenCode" => (
            "opencode",
            &["api", "get", "/api/experimental/usage/limits"],
        ),
        "Antigravity" => ("agy", &["usage", "--json"]),
        _ => return Err("Unknown provider".into()),
    };
    let home = env::var("HOME")?;
    let mut path = format!(
        "/opt/homebrew/bin:/usr/local/bin:{home}/.local/bin:{home}/.opencode/bin:{home}/.npm-global/bin:{}",
        env::var("PATH")?
    );
    if let Some(dir) = executable
        .as_deref()
        .and_then(|path| std::path::Path::new(path).parent())
    {
        path = format!("{}:{path}", dir.display());
    }
    let mut child = Command::new(executable.as_deref().unwrap_or(bin))
        .env("PATH", path)
        .current_dir(env::temp_dir())
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .args(args)
        .spawn()
        .map_err(|_| format!("Check {bin} installation"))?;
    let mut input = child.stdin.take().unwrap();
    let output = child.stdout.take().unwrap();
    let (tx, rx) = std::sync::mpsc::channel();
    thread::spawn(move || {
        let read = || -> Result<Value> {
            if bin == "codex" {
                writeln!(
                    input,
                    "{}",
                    json!({"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotasurf","version":"1"}}})
                )?;
            }
            if bin == "claude" {
                writeln!(
                    input,
                    "{}",
                    json!({"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}})
                )?;
            }
            let mut pipe = (bin == "codex").then_some(input);
            if bin == "agy" || bin == "opencode" {
                return Ok(serde_json::from_reader(output)?);
            }
            for line in BufReader::new(output).lines() {
                let Ok(v) = serde_json::from_str::<Value>(&line?) else {
                    continue;
                };
                if v["id"] == 1 {
                    let stdin = pipe.as_mut().ok_or("Unexpected response")?;
                    writeln!(stdin, "{}", json!({"method":"initialized"}))?;
                    writeln!(
                        stdin,
                        "{}",
                        json!({"id":2,"method":"account/rateLimits/read"})
                    )?;
                }
                if v["id"] == 2 {
                    let result = &v["result"];
                    let codex = &result["rateLimitsByLimitId"]["codex"];
                    return Ok(if codex.is_object() {
                        codex
                    } else {
                        &result["rateLimits"]
                    }
                    .clone());
                }
                if v["response"]["request_id"] == "usage" {
                    return Ok(v["response"]["response"]["rate_limits"].clone());
                }
            }
            Err("Check CLI sign-in".into())
        };
        let _ = tx.send(read().map_err(|_| "Check CLI sign-in or connection".to_string()));
    });
    let result = rx.recv_timeout(Duration::from_secs(22));
    let _ = child.kill();
    let _ = child.wait();
    Ok(result.map_err(|_| "Request timed out")??)
}
fn meters(provider: &str, v: &Value) -> Vec<Value> {
    let mut rows = vec![];
    let mut add = |group: &str, window: &str, left: Option<f64>, reset: Option<i64>| {
        if let Some(percent) = left.filter(|p| (0.0..=100.0).contains(p)) {
            rows.push(json!({"group":group,"window":window,"left":percent,"reset":reset}));
        }
    };
    let iso = |val: &Value| {
        DateTime::parse_from_rfc3339(val.as_str()?)
            .ok()
            .map(|t| t.timestamp())
    };
    let remaining = |val: &Value| val.as_f64().map(|used| 100. - used);
    match provider {
        "Codex" => {
            for key in ["primary", "secondary"] {
                let w = &v[key];
                let label = match w["windowDurationMins"].as_i64() {
                    Some(300) => "5h",
                    Some(10080) => "Weekly",
                    _ => continue,
                };
                add(
                    "",
                    label,
                    remaining(&w["usedPercent"]),
                    w["resetsAt"].as_i64(),
                );
            }
        }
        "Claude" => {
            for (key, label) in [("five_hour", "5h"), ("seven_day", "Weekly")] {
                let w = &v[key];
                add(
                    "",
                    label,
                    remaining(&w["utilization_precise"]).or_else(|| remaining(&w["utilization"])),
                    iso(&w["resets_at"]),
                );
            }
        }
        "OpenCode" => {
            for (key, label) in [
                ("rolling", "5h"),
                ("weekly", "Weekly"),
                ("monthly", "Monthly"),
            ] {
                let w = &v["data"]["go"][key];
                add(
                    "",
                    label,
                    remaining(&w["percent"]),
                    // OpenCode reports a moving "now + 5h" even before the first request.
                    w["resetsAt"]
                        .as_i64()
                        .filter(|_| key != "rolling" || w["percent"].as_f64() != Some(0.))
                        .map(|t| t / 1000),
                );
            }
        }
        "Antigravity" => {
            for group in v["command"]["data"]["groups"]
                .as_array()
                .into_iter()
                .flatten()
            {
                for w in group["buckets"].as_array().into_iter().flatten() {
                    let label = match w["window"].as_str() {
                        Some("5h") => "5h",
                        Some("weekly") => "Weekly",
                        _ => continue,
                    };
                    add(
                        group["name"].as_str().unwrap_or("Models"),
                        label,
                        w["remaining_fraction"].as_f64().map(|p| 100. * p),
                        iso(&w["reset_time"]),
                    );
                }
            }
        }
        _ => (),
    }
    rows.sort_by_key(|r| match r["window"].as_str() {
        Some("5h") => 0,
        Some("Weekly") => 1,
        _ => 2,
    });
    rows
}
fn main() {
    let provider = env::args().nth(1).unwrap_or_default();
    let result = match read_provider(&provider, env::args().nth(2)) {
        Ok(v) => {
            let rows = meters(&provider, &v);
            if rows.is_empty() {
                json!({"error":"No quota data · check sign-in"})
            } else {
                json!({"rows":rows})
            }
        }
        Err(e) => json!({"error":e.to_string()}),
    };
    println!("{result}");
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn idle_or_missing_windows_have_no_invented_reset() {
        let data = json!({"data":{"go":{"rolling":{"percent":0,"resetsAt":1700000000000_i64},"weekly":{"percent":20,"resetsAt":1700000000000_i64}}}});
        let rows = meters("OpenCode", &data);
        assert!(rows[0]["reset"].is_null());
        assert_eq!(rows[1]["reset"], 1700000000);
        assert_eq!(rows.len(), 2);
    }
    #[test]
    fn windows_are_identified_by_duration() {
        let data = json!({"primary":{"usedPercent":90,"windowDurationMins":10080},"secondary":{"usedPercent":100,"windowDurationMins":300}});
        let rows = meters("Codex", &data);
        assert_eq!(rows[0]["left"], 0.0);
        assert_eq!(rows[1]["window"], "Weekly");
    }
    #[test]
    fn fractional_percentages_and_unknown_values() {
        let rows = meters(
            "Claude",
            &json!({"seven_day":{"utilization":96,"utilization_precise":95.3},"five_hour":null}),
        );
        assert_eq!(rows.len(), 1);
        assert!((rows[0]["left"].as_f64().unwrap() - 4.7).abs() < 0.001);
        let rows = meters(
            "Antigravity",
            &json!({"command":{"data":{"groups":[{"name":"Gemini","buckets":[{"window":"5h","remaining_fraction":0.32},{"window":"weekly","remaining_fraction":2}]}]}}}),
        );
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0]["left"], 32.0);
    }
}
