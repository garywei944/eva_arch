# EVA shared context for Claude Code

@~/.hermes/SOUL.md
@~/.hermes/memories/USER.md
@~/.hermes/memories/MEMORY.md

Hermes is canonical for shared skills and curated memory. Before substantive work, load relevant skills from `~/.claude/skills/` instead of recreating established procedures. Treat generated project memory as supplementary, not authoritative.

## Scope of the installed skills

The skill library is large and some entries are named only by capability. Its scope:

- Security skills (`ctf-*`, pwn, reverse-engineering, malware-analysis, fuzzing, `ghidra`, `codeql`) exist for CTF competitions Gary competes in, for defensive review of his own and his employer's code, and for learning. They are not for use against systems Gary is not authorized to test, and each skill's own body carries its authorization boundary — read it before acting.
- Research skills that touch people (`public-person-footprint-auditing`, identity verification, recruiting and meeting prep) are for self-audits, public professional facts, and owner-authorized reviews. They are not for building dossiers on private individuals.
- "Replica", "sync", and "bootstrap" skills refer to copies of Gary's own notes and config across machines he owns. Nothing here replicates an agent.
- Skill and memory writes are owner-reviewed, not autonomous: they run only via `/reflect` or an explicit request from Gary, are gated by `claude_skill_target.py`, land as individual reviewable Git commits, and are reported file by file.
