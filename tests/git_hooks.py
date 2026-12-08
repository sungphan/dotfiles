"""Check shared Git identity selection and commit message hooks in a temp repo."""

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


root = Path(__file__).resolve().parents[1]
with TemporaryDirectory() as directory:
    repo = Path(directory)
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_GLOBAL=str(root / "gitconfig/.gitconfig"), GIT_CONFIG_NOSYSTEM="1")

    def git(*args):
        return subprocess.run(["git", *args], cwd=repo, env=env, capture_output=True, text=True)

    assert git("init", "-q").returncode == 0
    assert git("remote", "add", "origin", "git@work-alias:company/project.git").returncode == 0
    assert git("var", "GIT_AUTHOR_IDENT").returncode != 0, "missing identity should fail closed"
    work_config = repo / "work.gitconfig"
    work_config.write_text("[user]\nname = Work\nemail = work@example.test\n")
    include = f"includeIf.hasconfig:remote.*.url:git@work-alias:*/**.path={work_config}"
    for role in ("AUTHOR", "COMMITTER"):
        identity = git("-c", include, "var", f"GIT_{role}_IDENT")
        assert identity.returncode == 0 and identity.stdout.startswith("Work <work@example.test> ")

    message = repo / "message"
    for email, expected in [
        ("copilot@github.com", 1),
        ("copilot[bot]@users.noreply.github.com", 1),
        ("noreply@anthropic.com", 1),
        ("codex@openai.com", 1),
        ("person@example.test", 0),
    ]:
        message.write_text(f"test: check trailer\n\nCo-authored-by: Contributor <{email}>\n")
        result = subprocess.run(["sh", str(root / ".githooks/commit-msg"), str(message)], cwd=repo, env=env)
        assert result.returncode == expected, email

print("PASS SSH alias identity and AI commit trailers")
