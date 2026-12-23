use super::{Meter, Provider, Window, remaining};
use crate::cli::{Cli, NO_RESPONSE, Result, messages, send};
use serde_json::{Value, json};
use std::io::{Read, Write};

pub const PROVIDER: Provider = Provider {
    id: "Codex",
    binary: "codex",
    fetch,
};

fn fetch(cli: &Cli) -> Result<Vec<Meter>> {
    let command = cli.command(&["app-server"]);
    Ok(parse(&cli.run(command, read)?))
}

/// Codex app-server JSON-RPC.
fn read(mut input: impl Write, output: impl Read) -> Result<Value> {
    let mut messages = messages(output);
    send(
        &mut input,
        json!({"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotasurf","version":"1"}}}),
    )?;
    messages.find(|v| v["id"] == 1).ok_or(NO_RESPONSE)?;
    send(&mut input, json!({"method":"initialized"}))?;
    send(
        &mut input,
        json!({"id":2,"method":"account/rateLimits/read"}),
    )?;
    let reply = messages.find(|v| v["id"] == 2).ok_or(NO_RESPONSE)?;
    let result = &reply["result"];
    let codex = &result["rateLimitsByLimitId"]["codex"];
    Ok(if codex.is_object() {
        codex
    } else {
        &result["rateLimits"]
    }
    .clone())
}

fn parse(v: &Value) -> Vec<Meter> {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::tidy;

    #[test]
    fn codex_prefers_its_own_limit_over_the_fallback() {
        let run = |result: &str| {
            let output = format!("{{\"id\":1}}\n{{\"id\":2,\"result\":{result}}}\n");
            read(vec![], output.as_bytes()).unwrap()
        };
        assert_eq!(run(r#"{"rateLimits":3}"#), 3);
        assert_eq!(
            run(r#"{"rateLimits":3,"rateLimitsByLimitId":{"codex":{"a":1}}}"#)["a"],
            1
        );
    }
    #[test]
    fn codex_windows_are_identified_by_duration() {
        let rows = tidy(parse(
            &json!({"primary":{"usedPercent":90,"windowDurationMins":10080},"secondary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":1700000000}}),
        ));
        assert_eq!(rows[0].window, Window::FiveHour);
        assert_eq!(rows[0].left, Some(0.));
        assert_eq!(rows[0].reset, Some(1700000000));
        assert_eq!(rows[1].window, Window::Weekly);
    }
}
