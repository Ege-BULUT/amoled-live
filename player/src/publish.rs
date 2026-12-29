//! Sending a wallpaper to the public repository.
//!
//! Remix: posted to the relay, which opens a pull request. No account.
//! Original: a pull request from your own GitHub account, through the `gh` tool.
use crate::{format, format::Wallpaper, pack};
use std::{io::Write, path::Path, process::Command};

const REPOSITORY: &str = "Ege-BULUT/amoled-live";
const RELAY: &str = "https://amoled-live-relay.vercel.app/api/remix";

pub fn run(dir: &Path, yes: bool) -> Result<(), String> {
    let files = format::read_folder(dir)?;
    let w = Wallpaper::from_files(&files)?;
    let package = pack::pack(&files)?;
    let m = &w.manifest;
    let relay = std::env::var("AMOLED_RELAY").unwrap_or(RELAY.into());
    let remix = m.remix_of.is_some();
    println!("{} by {}, {} KB: {}", m.title, m.author, package.len().div_ceil(1024), files.keys().cloned().collect::<Vec<_>>().join(", "));
    println!("It becomes public under {} in github.com/{REPOSITORY}.", m.license);
    println!("Sent {}.", if remix { format!("to {relay}, without an account") } else { "from your GitHub account".into() });
    if !yes {
        print!("Publish? [y/N] ");
        let _ = std::io::stdout().flush();
        let mut line = String::new();
        std::io::stdin().read_line(&mut line).map_err(|e| e.to_string())?;
        if !line.trim().eq_ignore_ascii_case("y") {
            return Err("nothing was sent".into());
        }
    }
    if remix { send(&relay, &package) } else { pull_request(&files, m) }
}

fn send(relay: &str, package: &[u8]) -> Result<(), String> {
    let mut reply = crate::gallery::http()
        .post(relay)
        .header("Content-Type", "application/octet-stream")
        .send(package)
        .map_err(|e| format!("{relay}: {e}"))?;
    let text = reply.body_mut().read_to_string().map_err(|e| e.to_string())?;
    if !reply.status().is_success() {
        return Err(text);
    }
    println!("{text}");
    Ok(())
}

fn tool(program: &str, dir: &Path, args: &[&str]) -> Result<String, String> {
    let out = Command::new(program).current_dir(dir).args(args).output();
    let out = out.map_err(|_| format!("{program} is not installed. Originals need it: https://cli.github.com"))?;
    if !out.status.success() {
        return Err(format!("{program} {}: {}", args[0], String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
}

fn pull_request(files: &format::Files, m: &format::Manifest) -> Result<(), String> {
    let here = Path::new(".");
    let login = tool("gh", here, &["api", "user", "-q", ".login"])?;
    if m.author != login {
        return Err(format!("the author of an original must be your GitHub name: set \"author\": \"{login}\""));
    }
    let temporary = std::env::temp_dir().join(format!("amoled-publish-{}", std::process::id()));
    std::fs::create_dir_all(&temporary).map_err(|e| e.to_string())?;
    let result = (|| {
        let owner = login.eq_ignore_ascii_case(REPOSITORY.split('/').next().unwrap());
        if !owner {
            tool("gh", here, &["repo", "fork", REPOSITORY, "--clone=false"])?;
        }
        let clone = ["repo", "clone", REPOSITORY, ".", "--", "--depth=1", "--filter=blob:none"];
        tool("gh", &temporary, &clone)?;
        let branch = format!("wallpaper/{}", m.id);
        tool("git", &temporary, &["checkout", "-b", &branch])?;
        let folder = format!("wallpapers/{}", m.id);
        pack::write_folder(files, &temporary.join(&folder))?;
        tool("git", &temporary, &["add", &folder])?;
        let title = format!("Add wallpaper: {}", m.title);
        tool("git", &temporary, &["commit", "-m", &title])?;
        let target = if owner { REPOSITORY.into() } else { format!("{login}/amoled-live") };
        tool("git", &temporary, &["push", &format!("https://github.com/{target}.git"), &branch])?;
        let head = if owner { branch } else { format!("{login}:{branch}") };
        tool("gh", &temporary, &["pr", "create", "--repo", REPOSITORY, "--head", &head, "--title", &title, "--body", &m.description])
    })();
    let _ = std::fs::remove_dir_all(&temporary);
    println!("{}", result?);
    Ok(())
}
