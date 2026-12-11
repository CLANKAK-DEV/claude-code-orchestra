# Skills

## Required
- **[Superpowers](https://github.com/obra/superpowers)** provides the process skills the orchestrator and agents use: brainstorming, writing-plans, test-driven-development, systematic-debugging, requesting and receiving code review, verification-before-completion, subagent-driven-development, executing-plans, dispatching-parallel-agents, using-git-worktrees and finishing-a-development-branch. Install it once:
  ```
  claude plugin install superpowers@claude-plugins-official
  ```
- **orchestrate** (included) is the detailed orchestration playbook. It loads only for multi-agent or multi-phase work.

## Optional domain skills
Agents name these where they help, and **skip them when they are not installed**. None ships with this project. Install only skills you trust; read a skill before installing it, because it is a set of instructions Claude will follow.

| Skill name | Used by | Purpose | Source |
|---|---|---|---|
| `frontend-design` | frontend | Design direction for new UI | [anthropics/skills](https://github.com/anthropics/skills) |
| `webapp-testing` | frontend, verifier | Playwright checks of local web apps | [anthropics/skills](https://github.com/anthropics/skills) |
| `ui-ux-pro-max` | frontend, flutter-engineer | Design-system data, UX and accessibility gates | search by name |
| `react-best-practices` | frontend, backend, code-reviewer | React and Next.js performance rules | search by name |
| `web-design-guidelines` | frontend, code-reviewer | Web interface review rules | search by name |
| `soft-skill`, `minimalist-skill`, `gpt-tasteskill`, `redesign-skill` | frontend | Visual style skills: use only **one** per project | search by name |
| `security-audit` | security, firebase-engineer, code-reviewer | Security review method | search by name |
| `agentic-actions-auditor` | security, mobile-release, code-reviewer | GitHub Actions that call AI agents | search by name |
| `audit-context-building` | security, architect | Understanding unfamiliar code before an audit | search by name |
| `graphify` | backend, architect | Code knowledge graph for orientation (query only) | PyPI package `graphifyy` |
| `flutter-mobile-polish` | flutter-engineer | Flutter UI quality gates | write your own or search |
| `flutter-ci-cd` | mobile-release | Flutter CI/CD playbook | write your own or search |
| `android-apk-source-recovery` | security | APK analysis for apps you own | write your own or search |
| `humanizer:humanizer`, `project-security-auditor:project-security-auditor` | docs-writer, security | Prose clean-up; full repo audits (plugins) | plugin marketplaces |
| `brandkit`, `imagegen-frontend-mobile` | main session | Image concepts (needs an image tool) | search by name |

"Search by name" means this project has not verified an upstream source to link. Check a skill's license and content before installing it.

After installing skills, run `~/.claude/tools/Test-ClaudeSetup.ps1`. Check A09 lists the optional skills that are still missing.

## Precedence
- **General:** your instructions in chat → CLAUDE.md → ORCHESTRATOR.md → Superpowers → domain skills → agent defaults.
- **Design:** the brief beats a general design skill, which beats the project's one style skill, which beats the accessibility gates. Reduced motion, visible focus and text of at least 12px are always required.
