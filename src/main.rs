mod devin;
mod providers;

use providers::{Protocol, Provider};
use serde_json::{Value, json};
use std::{
    env,
    io::{BufRead, BufReader, Read, Write},
    path::Path,
    process::{Command, Stdio},
    sync::mpsc,
    thread,
    time::Duration,
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

const NO_RESPONSE: &str = "Check CLI sign-in or connection";
const UNEXPECTED_OUTPUT: &str = "Unexpected CLI output · check sign-in or CLI version";
const NO_QUOTA: &str = "No quota data · check sign-in or CLI version";

fn read_usage(provider: &Provider, executable: Option<&str>) -> Result<Value> {
    let home = env::var("HOME")?;
    let mut path = format!(
        "/opt/homebrew/bin:/usr/local/bin:{home}/.local/bin:{home}/.opencode/bin:{home}/.npm-global/bin:{}",
        env::var("PATH")?
    );
    if let Some(dir) = executable.and_then(|path| Path::new(path).parent()) {
        path = format!("{}:{path}", dir.display());
    }
    let protocol = provider.protocol();
    let program = Path::new(executable.unwrap_or(provider.binary));
    let sandbox;
    let mut command = match protocol {
        Protocol::DevinTerminal => {
            sandbox = devin::Sandbox::new()?;
            sandbox.command(program, provider.args())
        }
        _ => {
            let mut command = Command::new(program);
            command.args(provider.args()).current_dir(env::temp_dir());
            command
        }
    };
    let mut child = command
        .env("PATH", path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| format!("Check {} installation", provider.binary))?;
    let input = child.stdin.take().unwrap();
    let output = child.stdout.take().unwrap();
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        let result = match protocol {
            Protocol::Json => {
                drop(input);
                read_json(output)
            }
            Protocol::ClaudeStream => read_claude(input, output),
            Protocol::CodexRpc => read_codex(input, output),
            Protocol::DevinTerminal => devin::read(input, output),
        };
        let _ = tx.send(result.map_err(|e| e.to_string()));
    });
    let result = rx.recv_timeout(Duration::from_secs(22));
    let _ = child.kill();
    let _ = child.wait();
    Ok(result.map_err(|_| "Request timed out")??)
}

fn read_json(output: impl Read) -> Result<Value> {
    serde_json::from_reader(output).map_err(|e| {
        if e.is_syntax() {
            UNEXPECTED_OUTPUT.into()
        } else {
            NO_RESPONSE.into()
        }
    })
}

/// JSON messages from a line-based CLI. Other output is skipped.
fn messages(output: impl Read) -> impl Iterator<Item = Value> {
    BufReader::new(output)
        .lines()
        .map_while(|line| line.ok())
        .filter_map(|line| serde_json::from_str(&line).ok())
}

fn send(input: &mut impl Write, message: Value) -> Result<()> {
    writeln!(input, "{message}").map_err(|_| NO_RESPONSE.into())
}

fn read_claude(mut input: impl Write, output: impl Read) -> Result<Value> {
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

fn read_codex(mut input: impl Write, output: impl Read) -> Result<Value> {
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

fn collect(id: &str, executable: Option<&str>) -> Result<Value> {
    let provider = Provider::find(id).ok_or("Unknown provider")?;
    let rows: Vec<Value> = provider
        .meters(&read_usage(provider, executable)?)
        .into_iter()
        .map(|m| json!({"group":m.group,"window":m.window.label(),"left":m.left,"reset":m.reset}))
        .collect();
    if rows.is_empty() {
        return Err(NO_QUOTA.into());
    }
    Ok(json!({"rows":rows}))
}

fn main() {
    let id = env::args().nth(1).unwrap_or_default();
    let executable = env::args().nth(2);
    let result =
        collect(&id, executable.as_deref()).unwrap_or_else(|e| json!({"error":e.to_string()}));
    println!("{result}");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn json_errors_separate_silence_from_unexpected_output() {
        let error = |output: &str| read_json(output.as_bytes()).unwrap_err().to_string();
        assert_eq!(error(""), NO_RESPONSE);
        assert_eq!(error("Please sign in"), UNEXPECTED_OUTPUT);
        assert_eq!(read_json(&b"{\n\"a\":1\n}\n"[..]).unwrap()["a"], 1);
    }
    #[test]
    fn claude_finds_its_reply_between_other_lines() {
        let output = "log\n{\"type\":\"system\"}\n{\"response\":{\"request_id\":\"usage\",\"response\":{\"rate_limits\":{\"a\":1}}}}\n";
        let mut input = vec![];
        assert_eq!(read_claude(&mut input, output.as_bytes()).unwrap()["a"], 1);
        assert!(String::from_utf8(input).unwrap().contains("get_usage"));
        assert!(read_claude(vec![], &b"log\n"[..]).is_err());
    }
    #[test]
    fn codex_prefers_its_own_limit_over_the_fallback() {
        let run = |result: &str| {
            let output = format!("{{\"id\":1}}\n{{\"id\":2,\"result\":{result}}}\n");
            read_codex(vec![], output.as_bytes()).unwrap()
        };
        assert_eq!(run(r#"{"rateLimits":3}"#), 3);
        assert_eq!(
            run(r#"{"rateLimits":3,"rateLimitsByLimitId":{"codex":{"a":1}}}"#)["a"],
            1
        );
    }
}
