const express = require("express");
const cors = require("cors");
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execFile } = require("child_process");

const app = express();
const PORT = process.env.PORT || 4545;
const ROOT_DIR = path.resolve(__dirname, "..");
const DATA_DIR = path.join(__dirname, "data");
const WORKSPACES_DIR = path.join(ROOT_DIR, "workspaces");
const PROGRESS_FILE = path.join(DATA_DIR, "progress.json");

if (!fs.existsSync(DATA_DIR)) fs.mkdirSync(DATA_DIR, { recursive: true });
if (!fs.existsSync(WORKSPACES_DIR)) fs.mkdirSync(WORKSPACES_DIR, { recursive: true });

app.use(cors());
app.use(express.json({ limit: "1mb" }));
app.use(express.static(path.join(__dirname, "public")));
app.use("/assets", express.static(path.join(ROOT_DIR, "assets")));

function readJsonSafe(filePath, fallback) {
  try {
    if (fs.existsSync(filePath)) {
      return JSON.parse(fs.readFileSync(filePath, "utf8").replace(/^\uFEFF/, ""));
    }
  } catch (_err) {
    // ignore parse failure and return fallback
  }
  return fallback;
}

app.get("/api/health", (_req, res) => {
  res.json({ ok: true, app: "StackForge Learning Studio", port: PORT });
});

app.get("/api/curriculum", (_req, res) => {
  const data = readJsonSafe(path.join(__dirname, "curriculum.json"), { categories: [] });
  res.json(data);
});

app.get("/api/status", (_req, res) => {
  const installReport = readJsonSafe(path.join(ROOT_DIR, "install_report.json"), null);
  const verifyReport = readJsonSafe(path.join(ROOT_DIR, "verification_report.json"), []);
  let reportText = "";
  const txtPath = path.join(ROOT_DIR, "install_report.txt");
  if (fs.existsSync(txtPath)) {
    reportText = fs.readFileSync(txtPath, "utf8");
  }
  res.json({ installReport, verifyReport, reportText, rootDir: ROOT_DIR });
});

app.post("/api/verify", (_req, res) => {
  const scriptPath = path.join(ROOT_DIR, "scripts", "verify_and_fix.ps1");
  execFile(
    "powershell.exe",
    ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", scriptPath],
    { timeout: 60000, windowsHide: true },
    (error, stdout, stderr) => {
      const verifyReport = readJsonSafe(path.join(ROOT_DIR, "verification_report.json"), []);
      res.json({ ok: !error, stdout, stderr, verifyReport });
    }
  );
});

app.get("/api/progress", (_req, res) => {
  const progress = readJsonSafe(PROGRESS_FILE, {
    completedIds: [],
    quizScores: {},
    notes: {},
    bookmarks: [],
  });
  res.json(progress);
});

app.post("/api/progress", (req, res) => {
  const body = req.body || {};
  const next = {
    completedIds: Array.isArray(body.completedIds) ? body.completedIds : [],
    quizScores: body.quizScores && typeof body.quizScores === "object" ? body.quizScores : {},
    notes: body.notes && typeof body.notes === "object" ? body.notes : {},
    bookmarks: Array.isArray(body.bookmarks) ? body.bookmarks : [],
  };
  fs.writeFileSync(PROGRESS_FILE, JSON.stringify(next, null, 2), "utf8");
  res.json({ ok: true, progress: next });
});

function findPhpExe() {
  const wingetDir = path.join(process.env.LOCALAPPDATA || "", "Microsoft", "WinGet", "Packages");
  if (fs.existsSync(wingetDir)) {
    for (const entry of fs.readdirSync(wingetDir)) {
      if (entry.startsWith("PHP.PHP")) {
        const candidate = path.join(wingetDir, entry, "php.exe");
        if (fs.existsSync(candidate)) return candidate;
      }
    }
  }
  return "php";
}

function findJavaExe() {
  const localJava = path.join(ROOT_DIR, "tools", "jdk-21", "bin", "java.exe");
  if (fs.existsSync(localJava)) return localJava;
  return "java";
}

function findDotnetExe() {
  const localDotnet = path.join(process.env.LOCALAPPDATA || "", "Microsoft", "dotnet", "dotnet.exe");
  if (fs.existsSync(localDotnet)) return localDotnet;
  return "dotnet";
}

function runExec(cmd, args, cwd, timeoutMs = 10000) {
  return new Promise((resolve) => {
    execFile(cmd, args, { cwd, timeout: timeoutMs, windowsHide: true }, (err, stdout, stderr) => {
      resolve({
        ok: !err,
        exitCode: err && typeof err.code === "number" ? err.code : err ? 1 : 0,
        stdout: stdout || "",
        stderr: stderr || (err && !stderr ? err.message : ""),
      });
    });
  });
}

app.post("/api/run", async (req, res) => {
  const { language, code } = req.body || {};
  if (!language || typeof code !== "string") {
    return res.status(400).json({ ok: false, stderr: "language and code are required" });
  }

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "stackforge-"));
  try {
    const lang = language.toLowerCase();
    let result;

    if (lang === "javascript" || lang === "js") {
      const file = path.join(tmpDir, "snippet.js");
      fs.writeFileSync(file, code, "utf8");
      result = await runExec("node", [file], tmpDir);
    } else if (lang === "typescript" || lang === "ts") {
      const file = path.join(tmpDir, "snippet.ts");
      fs.writeFileSync(file, code, "utf8");
      const tscCmd = path.join(process.env.APPDATA || "", "npm", "tsc.cmd");
      if (fs.existsSync(tscCmd)) {
        const compileRes = await runExec(
          "cmd.exe",
          ["/c", tscCmd, "--target", "ES2022", "--module", "CommonJS", "--skipLibCheck", file],
          tmpDir,
          12000
        );
        result = compileRes.ok ? await runExec("node", [path.join(tmpDir, "snippet.js")], tmpDir) : compileRes;
      } else {
        result = { ok: false, exitCode: 1, stdout: "", stderr: "TypeScript compiler (tsc) not found." };
      }
    } else if (lang === "python") {
      const file = path.join(tmpDir, "snippet.py");
      fs.writeFileSync(file, code, "utf8");
      result = await runExec(process.platform === "win32" ? "python" : "python3", [file], tmpDir);
    } else if (lang === "sql") {
      const sqlFile = path.join(tmpDir, "query.sql");
      const pyRunner = path.join(tmpDir, "run_sql.py");
      fs.writeFileSync(sqlFile, code, "utf8");
      fs.writeFileSync(
        pyRunner,
        [
          "import sqlite3, sys",
          "conn = sqlite3.connect(':memory:')",
          "cur = conn.cursor()",
          "sql = open(sys.argv[1], 'r', encoding='utf-8').read()",
          "statements = [s.strip() for s in sql.split(';') if s.strip()]",
          "for stmt in statements:",
          "    cur.execute(stmt)",
          "    if cur.description:",
          "        cols = [d[0] for d in cur.description]",
          "        print(' | '.join(cols))",
          "        print('-' * (len(' | '.join(cols)) + 2))",
          "        for row in cur.fetchall():",
          "            print(' | '.join(str(x) for x in row))",
          "    else:",
          "        print(f'Executed OK (rows affected: {cur.rowcount})')",
          "conn.commit()",
        ].join("\n"),
        "utf8"
      );
      result = await runExec(process.platform === "win32" ? "python" : "python3", [pyRunner, sqlFile], tmpDir);
    } else if (lang === "go") {
      const file = path.join(tmpDir, "main.go");
      fs.writeFileSync(file, code, "utf8");
      result = await runExec("go", ["run", file], tmpDir, 15000);
    } else if (lang === "php") {
      const file = path.join(tmpDir, "snippet.php");
      fs.writeFileSync(file, code, "utf8");
      result = await runExec(process.platform === "win32" ? findPhpExe() : "php", [file], tmpDir);
    } else if (lang === "java") {
      const file = path.join(tmpDir, "Main.java");
      fs.writeFileSync(file, code, "utf8");
      result = await runExec(process.platform === "win32" ? findJavaExe() : "java", [file], tmpDir, 15000);
    } else if (lang === "csharp" || lang === "cs") {
      const dotnet = findDotnetExe();
      const projDir = path.join(tmpDir, "App");
      fs.mkdirSync(projDir, { recursive: true });
      fs.writeFileSync(
        path.join(projDir, "App.csproj"),
        `<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><TargetFramework>net8.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup></Project>`,
        "utf8"
      );
      fs.writeFileSync(path.join(projDir, "Program.cs"), code, "utf8");
      result = await runExec(dotnet, ["run", "--nologo"], projDir, 25000);
    } else if (lang === "bash") {
      const file = path.join(tmpDir, "snippet.sh");
      fs.writeFileSync(file, code.replace(/\r\n/g, "\n"), "utf8");
      const gitBash = "C:\\Program Files\\Git\\bin\\bash.exe";
      const bashCmd = process.platform === "win32" ? (fs.existsSync(gitBash) ? gitBash : "bash") : "bash";
      result = await runExec(bashCmd, [file], tmpDir);
    } else if (lang === "html") {
      result = { ok: true, exitCode: 0, stdout: code, stderr: "", previewHtml: true };
    } else {
      result = {
        ok: false,
        exitCode: 1,
        stdout: "",
        stderr: `Direct browser execution is not enabled for '${language}'.`,
      };
    }

    res.json(result);
  } finally {
    try {
      fs.rmSync(tmpDir, { recursive: true, force: true });
    } catch (_e) {
      // ignore cleanup error
    }
  }
});

app.post("/api/scaffold", (req, res) => {
  const { name, template } = req.body || {};
  const safeName = String(name || "").replace(/[^a-zA-Z0-9_-]/g, "");
  if (!safeName) {
    return res.status(400).json({ ok: false, error: "Provide a valid project name (letters, numbers, -, _)." });
  }
  const dest = path.join(WORKSPACES_DIR, safeName);
  if (fs.existsSync(dest)) {
    return res.status(400).json({ ok: false, error: `Workspace '${safeName}' already exists.` });
  }
  fs.mkdirSync(dest, { recursive: true });

  const tpl = String(template || "node-express-ts");
  if (tpl === "node-express-ts") {
    fs.writeFileSync(
      path.join(dest, "package.json"),
      JSON.stringify({ name: safeName, version: "1.0.0", scripts: { dev: "ts-node index.ts" }, dependencies: { express: "^4.21.2" } }, null, 2)
    );
    fs.writeFileSync(
      path.join(dest, "index.ts"),
      `import express from "express";\nconst app = express();\napp.get("/", (_req, res) => res.json({ project: "${safeName}", stack: "StackForge" }));\napp.listen(3001, () => console.log("Listening on :3001"));\n`
    );
  } else if (tpl === "python-fastapi") {
    fs.writeFileSync(
      path.join(dest, "main.py"),
      `from fastapi import FastAPI\napp = FastAPI(title="${safeName}")\n@app.get("/")\ndef root():\n    return {"project": "${safeName}", "status": "ok"}\n`
    );
  } else if (tpl === "go-api") {
    fs.writeFileSync(path.join(dest, "go.mod"), `module ${safeName}\n\ngo 1.22\n`);
    fs.writeFileSync(
      path.join(dest, "main.go"),
      `package main\nimport ("fmt"; "net/http")\nfunc main() {\n\thttp.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) { fmt.Fprintf(w, "${safeName} OK") })\n\thttp.ListenAndServe(":8081", nil)\n}\n`
    );
  } else {
    fs.writeFileSync(path.join(dest, "index.html"), `<!DOCTYPE html><html><body><h1>${safeName}</h1></body></html>\n`);
  }

  res.json({ ok: true, workspacePath: dest, template: tpl });
});

app.post("/api/open-vscode", (req, res) => {
  const rel = (req.body && req.body.relativePath) || "templates/js-ts-node-express-nextjs";
  const target = path.resolve(ROOT_DIR, rel);
  if (!target.startsWith(ROOT_DIR) || !fs.existsSync(target)) {
    return res.status(400).json({ ok: false, error: "Invalid workspace path" });
  }
  const codeCmd = path.join(process.env.LOCALAPPDATA || "", "Programs", "Microsoft VS Code", "bin", "code.cmd");
  execFile("cmd.exe", ["/c", fs.existsSync(codeCmd) ? codeCmd : "code", target], { windowsHide: true }, (err) => {
    if (err) return res.status(500).json({ ok: false, error: err.message });
    res.json({ ok: true, opened: target });
  });
});

app.listen(PORT, () => {
  console.log(`StackForge Learning Studio listening on http://localhost:${PORT}`);
});
