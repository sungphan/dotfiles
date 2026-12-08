"""Lint the shared Agent Skills: frontmatter, names and links between skills."""

from pathlib import Path
import re


root = Path(__file__).resolve().parents[1] / "agents/skills"
skills = sorted(path.parent for path in root.glob("*/SKILL.md"))
names = {path.name for path in skills}
assert skills, "no skills found"

# "the `code-review` skill", "the implementation-plan skill", "(see `security-review`)"
reference = re.compile(r"`?([a-z][a-z0-9]*(?:-[a-z0-9]+)+)`? skill\b|\(see `([a-z][a-z0-9-]+)`")

for skill in skills:
    text = (skill / "SKILL.md").read_text()
    match = re.match(r"---\n(.*?)\n---\n", text, re.S)
    assert match, f"{skill.name}: missing frontmatter"
    fields = dict(line.split(": ", 1) for line in match.group(1).splitlines() if ": " in line)

    name = fields.get("name", "")
    assert name == skill.name, f"{skill.name}: name is {name!r}"
    assert re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) and len(name) <= 64, f"{name}: invalid name"

    description = fields.get("description", "")
    assert 0 < len(description) <= 1024, f"{name}: description length {len(description)}"
    assert re.search(r"\b(Use|when)\b", description), f"{name}: description says when to use it"

    body = text[match.end() :]
    for found in reference.finditer(body):
        target = found.group(1) or found.group(2)
        assert target in names, f"{name}: refers to missing skill {target!r}"

print(f"PASS {len(skills)} skills have valid frontmatter and references")
