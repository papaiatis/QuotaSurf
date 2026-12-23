//! Runs a provider's CLI and reads its output. Nothing here is specific to one provider.
use serde_json::Value;
use std::{
    env,
    io::{BufRead, BufReader, Read, Write},
    path::{Path, PathBuf},
    process::{ChildStdin, ChildStdout, Command, Stdio},
    sync::mpsc,
    thread,
    time::Duration,
};

pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

pub const NO_RESPONSE: &str = "Check CLI sign-in or connection";
pub const UNEXPECTED_OUTPUT: &str = "Unexpected CLI output · check sign-in or CLI version";
pub const NO_QUOTA: &str = "No quota data · check sign-in or CLI version";
const TIMEOUT: Duration = Duration::from_secs(22);

pub struct Cli {
    pub executable: PathBuf,
    binary: &'static str,
    path: String,
}

impl Cli {
    /// Uses `executable` if the app found one, otherwise looks for `binary` in PATH.
    pub fn new(binary: &'static str, executable: Option<&str>) -> Result<Self> {
        let home = env::var("HOME")?;
        let mut path = format!(
            "/opt/homebrew/bin:/usr/local/bin:{home}/.local/bin:{home}/.opencode/bin:{home}/.npm-global/bin:{}",
            env::var("PATH")?
        );
        if let Some(dir) = executable.and_then(|path| Path::new(path).parent()) {
            path = format!("{}:{path}", dir.display());
        }
        Ok(Self {
            executable: executable.unwrap_or(binary).into(),
            binary,
            path,
        })
    }

    pub fn command(&self, args: &[&str]) -> Command {
        let mut command = Command::new(&self.executable);
        command.args(args).current_dir(env::temp_dir());
        command
    }

    /// Runs `command`, lets `read` talk to it, and stops it when `read` finishes or time runs out.
    pub fn run(
        &self,
        mut command: Command,
        read: fn(ChildStdin, ChildStdout) -> Result<Value>,
    ) -> Result<Value> {
        let mut child = command
            .env("PATH", &self.path)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| format!("Check {} installation", self.binary))?;
        let input = child.stdin.take().unwrap();
        let output = child.stdout.take().unwrap();
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let _ = tx.send(read(input, output).map_err(|e| e.to_string()));
        });
        let result = rx.recv_timeout(TIMEOUT);
        let _ = child.kill();
        let _ = child.wait();
        Ok(result.map_err(|_| "Request timed out")??)
    }

    /// Runs a command that prints one JSON document.
    pub fn json(&self, args: &[&str]) -> Result<Value> {
        self.run(self.command(args), |input, output| {
            drop(input);
            read_json(output)
        })
    }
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
pub fn messages(output: impl Read) -> impl Iterator<Item = Value> {
    BufReader::new(output)
        .lines()
        .map_while(|line| line.ok())
        .filter_map(|line| serde_json::from_str(&line).ok())
}

pub fn send(input: &mut impl Write, message: Value) -> Result<()> {
    writeln!(input, "{message}").map_err(|_| NO_RESPONSE.into())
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
}
