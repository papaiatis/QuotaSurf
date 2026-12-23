use super::{Meter, Provider, Window, iso, remaining};
use crate::cli::{Cli, NO_RESPONSE, Result, messages, send};
use serde_json::{Value, json};
use std::io::{Read, Write};

pub const PROVIDER: Provider = Provider {
    id: "Claude",
    binary: "claude",
    fetch,
};

fn fetch(cli: &Cli) -> Result<Vec<Meter>> {
    let command = cli.command(&[
        "-p",
        "--verbose",
        "--no-session-persistence",
        "--input-format",
        "stream-json",
        "--output-format",
        "stream-json",
        "--settings",
        r#"{"disableAllHooks":true}"#,
    ]);
    Ok(parse(&cli.run(command, read)?))
}

/// Claude Code's `stream-json` control request.
fn read(mut input: impl Write, output: impl Read) -> Result<Value> {
    send(
        &mut input,
        json!({"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}),
    )?;
    // The CLI answers and exits when its input closes.
    drop(input);
    let reply = messages(output)
        .find(|v| v["response"]["request_id"] == "usage")
        .ok_or(NO_RESPONSE)?;
    Ok(reply["response"]["response"]["rate_limits"].clone())
}

fn parse(v: &Value) -> Vec<Meter> {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::tidy;

    #[test]
    fn claude_finds_its_reply_between_other_lines() {
        let output = "log\n{\"type\":\"system\"}\n{\"response\":{\"request_id\":\"usage\",\"response\":{\"rate_limits\":{\"a\":1}}}}\n";
        let mut input = vec![];
        assert_eq!(read(&mut input, output.as_bytes()).unwrap()["a"], 1);
        assert!(String::from_utf8(input).unwrap().contains("get_usage"));
        assert!(read(vec![], &b"log\n"[..]).is_err());
    }
    #[test]
    fn claude_prefers_precise_usage_and_skips_missing_windows() {
        let rows = tidy(parse(
            &json!({"seven_day":{"utilization":96,"utilization_precise":95.3,"resets_at":"2023-11-14T22:13:20Z"},"five_hour":null}),
        ));
        assert_eq!(rows.len(), 1);
        assert!((rows[0].left.unwrap() - 4.7).abs() < 0.001);
        assert_eq!(rows[0].reset, Some(1700000000));
        let rows = tidy(parse(&json!({"five_hour":{"utilization":40}})));
        assert_eq!(rows[0].left, Some(60.));
    }
}
