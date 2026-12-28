#!/usr/bin/env python3
"""Build what install-vm.sh copies into the VM (~/vm-test).

  payload.py REPO COMMIT NAME OUT

repos/    bare repositories that stubs/gh clones: mac-setup at COMMIT, a vault
          holding invented secrets, stand-ins for the private projects.
age-key   the vault's key, made here and thrown away with the VM.
posts.txt every job on this Mac, except somneo (it drives a real lamp).

runnerbar and ditherbuster are the real sources when ~/code has them, because
make install builds them; only their files travel, never credentials.
"""

import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

repo, commit, name, out = Path(sys.argv[1]), sys.argv[2], sys.argv[3], Path(sys.argv[4])
here = Path(__file__).resolve().parent
repos = out / "repos"
repos.mkdir(parents=True)


def git(*args, cwd=None):
    subprocess.run(
        ["git", "-c", "user.name=vm-test", "-c", "user.email=vm-test@localhost", *args],
        cwd=cwd, check=True, stdout=subprocess.DEVNULL,
    )


def make_repo(repo_name, files):
    """A bare repository with one commit on main holding files {path: text or bytes}."""
    with tempfile.TemporaryDirectory() as tmp:
        for path, content in files.items():
            target = Path(tmp, path)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content if isinstance(content, bytes) else content.encode())
            target.chmod(0o755 if path.endswith((".sh", ".py")) else 0o644)
        git("init", "-q", "-b", "main", cwd=tmp)
        git("add", "-Af", cwd=tmp)
        git("commit", "-q", "-m", "vm test", cwd=tmp)
        git("clone", "-q", "--bare", tmp, str(repos / f"{repo_name}.git"))


def array(source, variable):
    """The quoted entries of a bash array in projects.sh."""
    body = re.search(rf"^{variable}=\(\n(.*?)^\)", source, re.S | re.M).group(1)
    return re.findall(r'^\s*"(.*)"', body, re.M)


# --- mac-setup at the tested commit, as branch main --------------------------
with tempfile.TemporaryDirectory() as tmp:
    archive = subprocess.run(["git", "archive", commit], cwd=repo, check=True, capture_output=True).stdout
    subprocess.run(["tar", "-xf", "-", "-C", tmp], input=archive, check=True)
    git("init", "-q", "-b", "main", cwd=tmp)
    git("add", "-Af", cwd=tmp)
    git("commit", "-q", "-m", f"vm test of {commit}", cwd=tmp)
    git("clone", "-q", "--bare", tmp, str(repos / "mac-setup.git"))


def tested(path):
    return subprocess.run(["git", "show", f"{commit}:{path}"], cwd=repo, check=True,
                          capture_output=True, text=True).stdout


# --- stand-ins for the projects, with the installers projects.sh calls -------
projects = tested("projects.sh")
folders = {}
for entry in array(projects, "CLONES"):
    slug, _, folder = entry.partition(" ")
    folders[folder or slug.split("/")[1]] = (slug.split("/")[1], {"README.md": "Stand-in for the VM test\n"})

creates = {}  # (folder, script) -> paths from ~ that a real installer leaves
for entry in array(projects, "JOBS"):
    _, folder, label, command, _ = entry.split("|")
    creates.setdefault((folder, command), []).append(f"Library/LaunchAgents/{label}.plist")
for entry in array(projects, "TOOLS"):
    _, folder, path, command = entry.split("|")[:4]
    creates.setdefault((folder, command), []).append(path)

for (folder, command), paths in creates.items():
    script = next((w for w in command.split() if re.fullmatch(r"[^/].*\.(sh|py)", w)), None)
    if not script:
        continue  # a command of its own, e.g. container: run for real
    if script.endswith(".py"):
        text = ("import pathlib\n"
                f"for p in {paths!r}:\n"
                "    p = pathlib.Path.home() / p\n"
                "    p.parent.mkdir(parents=True, exist_ok=True)\n"
                "    p.touch()\n")
    else:
        text = "#!/bin/bash\nset -e\n" + "".join(
            f'mkdir -p "$HOME/{Path(p).parent}"; touch "$HOME/{p}"\n' for p in paths)
    folders[folder][1][script] = text

for repo_name, files in folders.values():
    make_repo(repo_name, files)

make_repo("agent-memory", {"general/MEMORY.md": "# VM test\n"})

for real in ("runnerbar", "ditherbuster"):
    source = Path.home() / "code" / real
    if (source / ".git").exists():
        git("clone", "-q", "--bare", "--depth", "1", source.as_uri(), str(repos / f"{real}.git"))
        # A bare clone remembers where it came from; the VM needs none of it.
        git("remote", "remove", "origin", cwd=repos / f"{real}.git")

# --- a vault with a throwaway key --------------------------------------------
key = out / "age-key"
subprocess.run(["age-keygen", "-o", str(key)], check=True, stderr=subprocess.DEVNULL)
recipient = subprocess.run(["age-keygen", "-y", str(key)], check=True, capture_output=True, text=True).stdout
secrets = {
    ".config/mac-setup/vm-test-all": "for every Mac\n",
    ".config/mac-setup/vm-test-desktop": "for a desktop Mac\n",
    "code/popina-tips/vm-test.env": "inside a project\n",
}
vault = {
    "recipient.txt": recipient,
    "roles.txt": "desktop .config/mac-setup/vm-test-desktop\n",
    "paths.txt": "",
    "index.tsv": "".join(f"{hashlib.sha256(t.encode()).hexdigest()}\t{p}\n" for p, t in secrets.items()),
}
for path, text in secrets.items():
    vault[f"vault/{path}.age"] = subprocess.run(
        ["age", "-r", recipient.strip()], input=text.encode(), check=True, capture_output=True).stdout
make_repo("mac-secrets", vault)

# --- the rest ----------------------------------------------------------------
(out / "posts.txt").write_text("".join(
    f"{line.split()[0]} {'old' if line.split()[0] == 'somneo' else name}\n"
    for line in tested("posts.txt").splitlines() if line.strip() and not line.startswith("#")))
(out / "name").write_text(name + "\n")
(out / "bootstrap.sh").write_text(tested("bootstrap.sh"))
shutil.copytree(here / "stubs", out / "stubs")
for file in ("guest.sh", "expected-manual-steps.txt"):
    shutil.copy(here / file, out / file)
