const assert = require("assert");
const { spawn } = require("child_process");
const fs = require("fs");
const path = require("path");

const PORT = 4549;
const BASE = `http://127.0.0.1:${PORT}`;
const ROOT_DIR = path.resolve(__dirname, "..");

async function waitForServer(retries = 20) {
  for (let i = 0; i < retries; i++) {
    try {
      const r = await fetch(`${BASE}/api/health`);
      if (r.ok) return;
    } catch (_e) {
      // retry
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error("Server failed to start");
}

async function main() {
  const srv = spawn("node", ["server.js"], {
    cwd: __dirname,
    env: { ...process.env, PORT: String(PORT) },
    stdio: "pipe",
  });

  try {
    await waitForServer();

    for (const staticPath of ["/", "/assets/logo.png", "/favicon.svg", "/manifest.webmanifest", "/sw.js", "/robots.txt", "/sitemap.xml"]) {
      const res = await fetch(`${BASE}${staticPath}`);
      assert.strictEqual(res.status, 200, `GET ${staticPath} must return 200`);
    }

    const html = await (await fetch(`${BASE}/`)).text();
    assert(html.includes("StackForge"), "HTML should include StackForge brand");

    const cur = await (await fetch(`${BASE}/api/curriculum`)).json();
    assert(Array.isArray(cur.categories) && cur.categories.length === 11, "Expected 11 curriculum categories");

    const status = await (await fetch(`${BASE}/api/status`)).json();
    assert(status.installReport, "installReport should be present");

    const runs = [
      { language: "javascript", code: "console.log('js-ok', 2 + 3);" },
      { language: "typescript", code: "const msg: string = 'ts-ok'; console.log(msg);" },
      { language: "python", code: "import fastapi, django; print('py-ok', fastapi.__version__)" },
      { language: "sql", code: "CREATE TABLE t(x INT); INSERT INTO t VALUES(42); SELECT x FROM t;" },
      { language: "go", code: "package main\nimport \"fmt\"\nfunc main(){ fmt.Println(\"go-ok\") }" },
      { language: "php", code: "<?php echo 'php-ok ' . PHP_VERSION;" },
      { language: "csharp", code: "Console.WriteLine(\"cs-ok\");" },
      { language: "bash", code: "echo bash-ok" },
      { language: "html", code: "<h1>html-ok</h1>" },
    ];

    const hasLocalJava = fs.existsSync(path.join(ROOT_DIR, "tools", "jdk-21", "bin", "java.exe"));
    if (hasLocalJava) {
      runs.push({
        language: "java",
        code: "public class Main { public static void main(String[] args) { System.out.println(\"java-ok\"); } }",
      });
    }

    for (const tc of runs) {
      const r = await fetch(`${BASE}/api/run`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(tc),
      });
      const body = await r.json();
      assert.strictEqual(body.ok, true, `Run failed for ${tc.language}: ${JSON.stringify(body)}`);
      console.log(`[PASS] ${tc.language} -> ${String(body.stdout).trim().replace(/\r?\n/g, " | ")}`);
    }

    // Test scaffolder endpoint & cleanup
    const scafName = "test-e2e-proj";
    const scafRes = await (
      await fetch(`${BASE}/api/scaffold`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ name: scafName, template: "node-express-ts" }),
      })
    ).json();
    assert.strictEqual(scafRes.ok, true, "Scaffold should succeed");
    assert(fs.existsSync(path.join(scafRes.workspacePath, "index.ts")), "Scaffolded index.ts must exist");
    fs.rmSync(scafRes.workspacePath, { recursive: true, force: true });
    console.log("[PASS] /api/scaffold");

    // Test progress + notes + bookmarks
    const progSave = await (
      await fetch(`${BASE}/api/progress`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          completedIds: ["html-css"],
          quizScores: { "html-css": true },
          notes: { "html-css": "test note" },
          bookmarks: ["html-css"],
        }),
      })
    ).json();
    assert.strictEqual(progSave.ok, true, "Progress save should succeed");

    await fetch(`${BASE}/api/progress`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ completedIds: [], quizScores: {}, notes: {}, bookmarks: [] }),
    });

    console.log("ALL STACKFORGE LEARNING STUDIO E2E TESTS PASSED!");
  } finally {
    srv.kill();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
