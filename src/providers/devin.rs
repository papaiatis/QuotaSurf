//! Devin reports its quota only in the terminal UI, so this runs `/usage` there and reads the
//! screen. `/usage` is a built-in command: it sends nothing to a model.
use super::{Meter, Provider, Window, remaining};
use crate::cli::{Cli, NO_RESPONSE, Result};
use serde_json::{Map, Value, json};
use std::{
    env, fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    process::{self, Command},
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

pub const PROVIDER: Provider = Provider {
    id: "Devin",
    binary: "devin",
    fetch,
};

const ARGS: &[&str] = &[
    "--process-model",
    "in-process",
    // The working folder is a new, empty one.
    "--respect-workspace-trust",
    "false",
];
/// Without this, every check would start the MCP servers that Devin imports from other tools.
const CONFIG: &str = r#"{"version":1,"shell":{"setup_complete":true},"read_config_from":{"agents_standard":false,"cursor":false,"windsurf":false,"claude":false,"copilot":false,"codex":false,"kiro":false,"opencode":false,"zed":false,"cloud":false}}"#;
/// Shown in the input box once the session accepts commands.
const READY: &str = "Ask Devin";
/// The sign-in menu. Return would open a browser there, so nothing is typed before `READY`.
const SIGN_IN: &str = "How would you like to log in";
const FRAME_END: &str = "\x1b[?2026l";

fn fetch(cli: &Cli) -> Result<Vec<Meter>> {
    let sandbox = Sandbox::new()?;
    let command = sandbox.command(&cli.executable, ARGS);
    Ok(parse(&cli.run(command, read)?))
}

/// Private config and an empty working folder, deleted after the check.
struct Sandbox(PathBuf);
impl Sandbox {
    fn new() -> Result<Self> {
        let sandbox = Self(env::temp_dir().join(format!("quotasurf-devin-{}", process::id())));
        fs::create_dir_all(sandbox.0.join("config/devin"))?;
        fs::create_dir_all(sandbox.0.join("work"))?;
        fs::write(sandbox.0.join("config/devin/config.json"), CONFIG)?;
        Ok(sandbox)
    }
    /// Runs the CLI in a pseudo-terminal from macOS's `script`.
    fn command(&self, executable: &Path, args: &[&str]) -> Command {
        let mut command = Command::new("/usr/bin/script");
        command
            .args(["-q", "/dev/null", "/bin/sh", "-c"])
            .arg(r#"stty rows 50 cols 120; exec "$0" "$@""#)
            .arg(executable)
            .args(args)
            .env("TERM", "xterm-256color")
            .env("XDG_CONFIG_HOME", self.0.join("config"))
            .current_dir(self.0.join("work"));
        command
    }
}
impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn read(mut input: impl Write, mut output: impl Read) -> Result<Value> {
    let mut screen = vec![];
    wait(&mut output, &mut screen, |text| {
        if text.contains(SIGN_IN) {
            return Some(Err(NO_RESPONSE.into()));
        }
        text.contains(READY).then_some(Ok(()))
    })?;
    input.write_all(b"/usage")?;
    // Return selects the command only after the completion list has opened.
    thread::sleep(Duration::from_millis(300));
    input.write_all(b"\r")?;
    screen.clear();
    wait(&mut output, &mut screen, |text| {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs();
        parse_screen(text, now as i64).map(Ok)
    })
}

/// Reads until `check` returns a result for the output so far.
fn wait<T>(
    output: &mut impl Read,
    screen: &mut Vec<u8>,
    check: impl Fn(&str) -> Option<Result<T>>,
) -> Result<T> {
    let mut chunk = [0; 8192];
    loop {
        let count = output.read(&mut chunk)?;
        if count == 0 {
            return Err(NO_RESPONSE.into());
        }
        screen.extend_from_slice(&chunk[..count]);
        if let Some(result) = check(&String::from_utf8_lossy(screen)) {
            return result;
        }
    }
}

/// The "Usage" block, once its frame is complete.
fn parse_screen(raw: &str, now: i64) -> Option<Value> {
    let (frames, _) = raw.rsplit_once(FRAME_END)?;
    let text = strip_ansi(frames);
    if text.contains("No quota data available") {
        return Some(json!({}));
    }
    // A new frame may start on the last line of the previous one, after a carriage return.
    let mut lines = text
        .split(['\r', '\n'])
        .map(str::trim)
        .skip_while(|line| *line != "Usage");
    lines.next()?;
    let mut usage = Map::new();
    for line in lines {
        let Some((window, rest)) = line.split_once(' ') else {
            continue;
        };
        let Some((used, rest)) = rest.split_once("% used") else {
            continue;
        };
        let used: Option<f64> = used.split_whitespace().last().and_then(|n| n.parse().ok());
        let reset = rest
            .split_once("resets in ")
            .and_then(|(_, left)| reset_time(left, now));
        usage.insert(window.into(), json!({"usedPercent":used,"resetsAt":reset}));
    }
    Some(Value::Object(usage))
}

/// Devin shows "22h 36m" or "3d 22h", rounded down. Its quotas reset on the hour, so rounding up
/// gives the same time on every check. A drifting time would look like a new quota window.
fn reset_time(left: &str, now: i64) -> Option<i64> {
    let mut seconds = None;
    for part in left.split_whitespace() {
        let Some((number, unit)) = part.split_at_checked(part.len() - 1) else {
            break;
        };
        let scale = match unit {
            "d" => 86400,
            "h" => 3600,
            "m" => 60,
            _ => break,
        };
        let Ok(number) = number.parse::<i64>() else {
            break;
        };
        seconds = Some(seconds.unwrap_or(0) + number * scale);
    }
    // The margin covers the delay between Devin's clock reading and ours.
    let time = now + seconds? - 5;
    Some((time + 3599).div_euclid(3600) * 3600)
}

fn strip_ansi(raw: &str) -> String {
    let mut text = String::new();
    let mut chars = raw.chars();
    while let Some(c) = chars.next() {
        if c != '\x1b' {
            text.push(c);
            continue;
        }
        match chars.next() {
            // Control sequence, ends with a letter or symbol.
            Some('[') => {
                chars.find(|c| ('@'..='~').contains(c));
            }
            // Window title or link, ends with BEL or ESC \.
            Some(']') => {
                let end = chars.find(|c| matches!(c, '\x07' | '\x1b'));
                if end == Some('\x1b') {
                    chars.next();
                }
            }
            _ => (),
        }
    }
    text
}

fn parse(v: &Value) -> Vec<Meter> {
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
    use crate::providers::tidy;

    const NOW: i64 = 1798017687; // 2026-12-23 09:21:27 UTC
    /// Output recorded from Devin CLI 3000.17.20, with a shorter bar.
    const USAGE: &str = "ctrl+v to paste image\x1b[?2026l\x1b[?2026h\r\x1b[4A\x1b[2K\r\x1b[1C\x1b[J\r \x1b[1mUsage\x1b[0m\r\n \x1b[38;5;244mDaily\x1b[0m   \x1b[38;5;238m■■■■\x1b[0m  7% used\x1b[38;5;244m · resets in 22h 37m\x1b[0m\r\n \x1b[38;5;244mWeekly\x1b[0m  \x1b[38;5;238m■■■■\x1b[0m  100% used\x1b[38;5;244m · resets in 3d 22h\x1b[0m\r\n\r\n \x1b[38;5;244mNo usage yet in this session.\x1b[0m\r\n";

    #[test]
    fn reads_the_usage_block_when_its_frame_is_complete() {
        assert_eq!(parse_screen(USAGE, NOW), None);
        let usage = parse_screen(&format!("{USAGE}{FRAME_END}"), NOW).unwrap();
        assert_eq!(
            usage,
            json!({"Daily":{"usedPercent":7.0,"resetsAt":1798099200},"Weekly":{"usedPercent":100.0,"resetsAt":1798358400}})
        );
    }
    #[test]
    fn missing_quota_is_empty() {
        let screen = format!("No quota data available.{FRAME_END}");
        assert_eq!(parse_screen(&screen, NOW), Some(json!({})));
    }
    #[test]
    fn reset_time_does_not_drift_between_checks() {
        let reset = 1798358400; // 2026-12-27 08:00:00 UTC
        for minute in 0..(4 * 24 * 60) {
            let now = reset - 60 - minute * 60;
            let left = reset - now;
            let label = match (left / 86400, left / 3600 % 24, left / 60 % 60) {
                (0, 0, m) => format!("{m}m"),
                (0, h, m) => format!("{h}h {m}m"),
                (d, h, _) => format!("{d}d {h}h"),
            };
            assert_eq!(reset_time(&label, now + 1), Some(reset), "{label}");
        }
        assert_eq!(reset_time("a moment", NOW), None);
    }
    #[test]
    fn nothing_is_typed_on_the_sign_in_screen() {
        let mut input = vec![];
        let screen = format!("{SIGN_IN}?\r\n ❭ 1 Log in with browser{FRAME_END}");
        assert!(read(&mut input, screen.as_bytes()).is_err());
        assert!(input.is_empty());
    }
    #[test]
    fn devin_has_daily_and_weekly_windows() {
        let rows = tidy(parse(
            &json!({"Weekly":{"usedPercent":40,"resetsAt":1700000000},"Daily":{"usedPercent":0,"resetsAt":null}}),
        ));
        assert_eq!((rows[0].window, rows[0].left), (Window::Daily, Some(100.)));
        assert_eq!((rows[1].window, rows[1].left), (Window::Weekly, Some(60.)));
        assert_eq!(rows[1].reset, Some(1700000000));
        assert!(tidy(parse(&json!({}))).is_empty());
    }
}
