<p align="center">
  <img src="assets/logo.png" alt="StackForge Logo" width="120" />
</p>

<h1 align="center">StackForge — Full-Stack Developer Auto-Installer &amp; Learning Studio</h1>

<p align="center">
  <strong>One-click full-stack environment setup, starter project scaffolder, and multi-language interactive coding studio for Windows, macOS, and Linux.</strong>
</p>

---

## Why StackForge?

**StackForge** automates installing, verifying, and learning the complete modern full-stack developer toolkit from a single entry point:

- **Core Languages**: HTML5, CSS3, JavaScript (ES2024+), TypeScript, SQL
- **Frontend Frameworks**: React, Next.js, Angular, Vue.js, Tailwind CSS, Bootstrap
- **Backend Runtimes & Frameworks**: Node.js, Express.js, NestJS, Python (Django, FastAPI, Uvicorn), Java (JDK 21, Spring Boot), C# (.NET 8 SDK, ASP.NET Core), Go, PHP 8.4 (Composer, Laravel)
- **Databases & ORMs**: PostgreSQL, MySQL, MongoDB, Redis, Prisma, Mongoose (+ ready-to-run Docker Compose stack)
- **IDEs & Editors**: VS Code (+ 15 full-stack extensions), Cursor, JetBrains Toolbox (WebStorm, IntelliJ IDEA, PyCharm)
- **Version Control, API & Testing**: Git, GitHub CLI (`gh`), GitLab CLI (`glab`), Bitbucket git workflows, Postman, Insomnia, Swagger/OpenAPI, Jest, Cypress, Playwright
- **DevOps, Containers & Cloud**: Docker, Kubernetes (`kubectl`), Nginx, Linux (WSL2 / Git Bash), AWS CLI, Vercel CLI, Netlify CLI, GitHub Actions
- **Package Managers & Build Tools**: npm, Yarn, pnpm, Vite, Webpack

---

## Quick Start (All Operating Systems)

### Windows (Single-Click)
Double-click **`Start-StackForge.bat`** (or **`Start-FullStack-Setup.bat`**) to:
1. Auto-install and verify all runtimes, CLIs, frameworks, VS Code extensions, and starter templates.
2. Auto-fix Windows `ExecutionPolicy` and `PATH` precedence issues.
3. Generate **`install_report.txt`** and launch **StackForge Learning Studio** at `http://localhost:4545`.

Double-click **`Launch-Learning-Studio.bat`** anytime later to open the Learning Studio directly.

### macOS & Linux
```bash
chmod +x Start-StackForge-Unix.sh scripts/install_all.sh
./Start-StackForge-Unix.sh
```

### Android (PWA, Termux & APK)
- **Installable PWA**: Open `http://localhost:4545` in Android Chrome / Edge and tap **Install App**.
- **Termux CLI**: Run `bash scripts/install_termux.sh` inside Termux to install Node.js, Python, Go, PHP, SQLite, and start the full StackForge server locally.
- **Native Android APK Project**: Located in `mobile-android/` and built automatically as `StackForge-v<version>-android.apk` in `.github/workflows/release.yml` (on GitHub Actions `ubuntu-latest` with Android SDK).

---

## Interactive Learning Studio Features

- **11 Curriculum Modules & Live Code Sandbox**: Execute HTML5/CSS3, JavaScript, TypeScript, Python, SQL, Go, PHP, Java, C#, and Bash live in the browser.
- **One-Click Project Scaffolder**: Generate runnable Node/Express/TS, FastAPI, Go, or HTML starter projects into `workspaces/`.
- **Study Notes & Continuous Voice Dictation**: Take lesson notes manually or via resilient continuous speech-to-text, plus lesson bookmarks and dark/light themes.
- **Environment & Report Dashboard**: Live CLI health checks and full `install_report.txt` viewer.

## Cross-Platform Release Packaging

Run `./scripts/build_releases.ps1` to package Windows (`.zip`), macOS/Linux (`.tar.gz`), Universal (`.zip`), and `SHA256SUMS.txt` into `releases/`.
