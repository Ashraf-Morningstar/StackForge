const state = {
  curriculum: [],
  activeLesson: null,
  progress: { completedIds: [], quizScores: {}, notes: {}, bookmarks: [] },
  voiceActive: false,
  recognition: null,
};

const els = {
  nav: document.getElementById("curriculum-nav"),
  search: document.getElementById("search-input"),
  tabLearn: document.getElementById("tab-learn"),
  tabEnv: document.getElementById("tab-env"),
  tabTools: document.getElementById("tab-tools"),
  viewLearn: document.getElementById("view-learn"),
  viewEnv: document.getElementById("view-env"),
  viewTools: document.getElementById("view-tools"),
  progressLabel: document.getElementById("progress-label"),
  progressFill: document.getElementById("progress-fill"),
  lessonCat: document.getElementById("lesson-category"),
  lessonTitle: document.getElementById("lesson-title"),
  lessonSummary: document.getElementById("lesson-summary"),
  lessonKeypoints: document.getElementById("lesson-keypoints"),
  quizQuestion: document.getElementById("quiz-question"),
  quizOptions: document.getElementById("quiz-options"),
  quizFeedback: document.getElementById("quiz-feedback"),
  codeEditor: document.getElementById("code-editor"),
  langSelect: document.getElementById("lang-select"),
  codeOutput: document.getElementById("code-output"),
  htmlPreview: document.getElementById("html-preview"),
  runStatus: document.getElementById("run-status"),
  btnRun: document.getElementById("btn-run-code"),
  btnReset: document.getElementById("btn-reset-code"),
  btnComplete: document.getElementById("btn-complete"),
  btnBookmark: document.getElementById("btn-bookmark"),
  btnTheme: document.getElementById("btn-theme"),
  btnReverify: document.getElementById("btn-reverify"),
  lessonNotes: document.getElementById("lesson-notes"),
  btnVoice: document.getElementById("btn-voice"),
  voiceStatus: document.getElementById("voice-status"),
  summaryGrid: document.getElementById("summary-grid"),
  verifyList: document.getElementById("verify-list"),
  reportText: document.getElementById("report-text"),
  scaffoldName: document.getElementById("scaffold-name"),
  scaffoldTpl: document.getElementById("scaffold-template"),
  btnScaffold: document.getElementById("btn-scaffold"),
  scaffoldResult: document.getElementById("scaffold-result"),
  bookmarksList: document.getElementById("bookmarks-list"),
};

function allLessons() {
  return state.curriculum.flatMap((c) => c.lessons.map((l) => ({ ...l, categoryTitle: c.title })));
}

function updateProgressUI() {
  const total = allLessons().length;
  const done = state.progress.completedIds.length;
  els.progressLabel.textContent = `${done} / ${total}`;
  const pct = total ? Math.round((done / total) * 100) : 0;
  els.progressFill.style.width = `${pct}%`;
  renderBookmarks();
}

function renderBookmarks() {
  if (!els.bookmarksList) return;
  const map = new Map(allLessons().map((l) => [l.id, l]));
  els.bookmarksList.innerHTML = "";
  const ids = state.progress.bookmarks || [];
  if (!ids.length) {
    els.bookmarksList.innerHTML = "<li class='muted'>No bookmarks yet. Click Bookmark on any lesson.</li>";
    return;
  }
  for (const id of ids) {
    const lesson = map.get(id);
    if (!lesson) continue;
    const li = document.createElement("li");
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "btn btn-ghost";
    btn.textContent = `${lesson.title} (${lesson.categoryTitle})`;
    btn.addEventListener("click", () => selectLesson(lesson, lesson.categoryTitle));
    li.appendChild(btn);
    els.bookmarksList.appendChild(li);
  }
}

async function saveProgress() {
  await fetch("/api/progress", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(state.progress),
  });
  updateProgressUI();
  renderSidebar();
}

function renderSidebar() {
  const q = (els.search.value || "").trim().toLowerCase();
  els.nav.innerHTML = "";

  for (const cat of state.curriculum) {
    const matched = cat.lessons.filter(
      (l) =>
        !q ||
        l.title.toLowerCase().includes(q) ||
        l.summary.toLowerCase().includes(q) ||
        cat.title.toLowerCase().includes(q)
    );
    if (!matched.length) continue;

    const group = document.createElement("div");
    const title = document.createElement("div");
    title.className = "cat-group-title";
    title.textContent = cat.title;
    group.appendChild(title);

    for (const lesson of matched) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "lesson-btn" + (state.activeLesson?.id === lesson.id ? " active" : "");
      const isDone = state.progress.completedIds.includes(lesson.id);
      btn.innerHTML = `<span>${lesson.title}</span>${isDone ? '<span class="done-dot">✓</span>' : ""}`;
      btn.addEventListener("click", () => selectLesson(lesson, cat.title));
      group.appendChild(btn);
    }
    els.nav.appendChild(group);
  }
}

function selectLesson(lesson, categoryTitle) {
  state.activeLesson = { ...lesson, categoryTitle };
  els.lessonCat.textContent = categoryTitle;
  els.lessonTitle.textContent = lesson.title;
  els.lessonSummary.textContent = lesson.summary;
  els.langSelect.value = lesson.language || "javascript";
  els.codeEditor.value = lesson.code;
  els.lessonNotes.value = (state.progress.notes && state.progress.notes[lesson.id]) || "";

  els.lessonKeypoints.innerHTML = "";
  for (const kp of lesson.keyPoints || []) {
    const li = document.createElement("li");
    li.textContent = kp;
    els.lessonKeypoints.appendChild(li);
  }

  const isDone = state.progress.completedIds.includes(lesson.id);
  els.btnComplete.textContent = isDone ? "Completed ✓" : "Mark Completed";
  const isBm = (state.progress.bookmarks || []).includes(lesson.id);
  els.btnBookmark.textContent = isBm ? "★ Bookmarked" : "☆ Bookmark";

  els.quizQuestion.textContent = lesson.quiz?.question || "";
  els.quizOptions.innerHTML = "";
  els.quizFeedback.textContent = "";
  if (lesson.quiz) {
    lesson.quiz.options.forEach((opt, idx) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "quiz-opt";
      btn.textContent = opt;
      btn.addEventListener("click", () => {
        const allOpts = els.quizOptions.querySelectorAll(".quiz-opt");
        allOpts.forEach((b) => b.classList.remove("correct", "wrong"));
        if (idx === lesson.quiz.answerIndex) {
          btn.classList.add("correct");
          els.quizFeedback.textContent = "Correct! " + lesson.quiz.explanation;
          els.quizFeedback.style.color = "#4ade80";
          state.progress.quizScores[lesson.id] = true;
          if (!state.progress.completedIds.includes(lesson.id)) {
            state.progress.completedIds.push(lesson.id);
          }
          saveProgress();
        } else {
          btn.classList.add("wrong");
          els.quizFeedback.textContent = "Try again! " + lesson.quiz.explanation;
          els.quizFeedback.style.color = "#f87171";
        }
      });
      els.quizOptions.appendChild(btn);
    });
  }

  els.htmlPreview.classList.add("hidden");
  els.codeOutput.classList.remove("hidden");
  els.codeOutput.textContent = 'Click "Run Code Live" to execute using your installed runtime.';
  els.runStatus.textContent = "";

  switchTab("learn");
  renderSidebar();
}

async function runCodeLive() {
  const language = els.langSelect.value;
  const code = els.codeEditor.value;
  els.runStatus.textContent = "Running...";

  if (language === "html") {
    els.codeOutput.classList.add("hidden");
    els.htmlPreview.classList.remove("hidden");
    els.htmlPreview.srcdoc = code;
    els.runStatus.textContent = "Rendered HTML5/CSS3 live";
    return;
  }

  els.htmlPreview.classList.add("hidden");
  els.codeOutput.classList.remove("hidden");

  try {
    const res = await fetch("/api/run", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ language, code }),
    });
    const data = await res.json();
    const combined = [data.stdout, data.stderr].filter(Boolean).join("\n").trim();
    els.codeOutput.textContent = combined || "(No output)";
    els.codeOutput.style.color = data.ok ? "var(--out-text)" : "#fca5a5";
    els.runStatus.textContent = data.ok ? "Exited 0" : `Exited ${data.exitCode ?? 1}`;
  } catch (err) {
    els.codeOutput.textContent = "Error reaching local runner: " + err.message;
    els.runStatus.textContent = "Failed";
  }
}

async function loadStatus() {
  const res = await fetch("/api/status");
  const data = await res.json();
  const s = data.installReport?.summary || {
    installed: 0, alreadyInstalled: 0, webServices: 0, notInstalled: 0, errors: 0,
  };

  els.summaryGrid.innerHTML = `
    <div class="stat-card"><div class="num" style="color:#4ade80">${s.installed}</div><div class="lbl">Newly Installed</div></div>
    <div class="stat-card"><div class="num" style="color:#38bdf8">${s.alreadyInstalled}</div><div class="lbl">Already Installed</div></div>
    <div class="stat-card"><div class="num" style="color:#a78bfa">${s.webServices}</div><div class="lbl">Cloud/Web Platforms</div></div>
    <div class="stat-card"><div class="num" style="color:#facc15">${s.notInstalled}</div><div class="lbl">Not Installed / Admin Req</div></div>
    <div class="stat-card"><div class="num" style="color:#f87171">${s.errors}</div><div class="lbl">Errors</div></div>
  `;

  els.verifyList.innerHTML = "";
  for (const item of data.verifyReport || []) {
    const row = document.createElement("div");
    row.className = "verify-row";
    row.innerHTML = `
      <div><strong>${item.Name}</strong> <span class="muted">(${item.Command})</span></div>
      <div class="${item.Ok ? "badge-ok" : "badge-miss"}">${item.Ok ? "READY" : "MISSING"} · ${item.Output || ""}</div>
    `;
    els.verifyList.appendChild(row);
  }

  els.reportText.textContent = data.reportText || "install_report.txt has not been generated yet.";
}

function switchTab(tab) {
  els.tabLearn.classList.toggle("active", tab === "learn");
  els.tabEnv.classList.toggle("active", tab === "env");
  els.tabTools.classList.toggle("active", tab === "tools");
  els.viewLearn.classList.toggle("active", tab === "learn");
  els.viewEnv.classList.toggle("active", tab === "env");
  els.viewTools.classList.toggle("active", tab === "tools");
  if (tab === "env") loadStatus();
}

function setupVoiceDictation() {
  const SpeechRec = window.SpeechRecognition || window.webkitSpeechRecognition;
  if (!SpeechRec) {
    els.btnVoice.disabled = true;
    els.voiceStatus.textContent = "Speech recognition unavailable in this browser; manual notes work offline.";
    return;
  }

  let committedText = "";
  let lastInterim = "";
  let isRestarting = false;

  const rec = new SpeechRec();
  rec.continuous = true;
  rec.interimResults = true;
  rec.maxAlternatives = 1;
  rec.lang = "en-US";
  state.recognition = rec;

  function scheduleRestart() {
    if (!state.voiceActive || isRestarting) return;
    isRestarting = true;
    setTimeout(() => {
      isRestarting = false;
      if (!state.voiceActive) return;
      try {
        rec.start();
      } catch (_err) {
        setTimeout(() => {
          if (state.voiceActive) {
            try { rec.start(); } catch (_e2) {}
          }
        }, 300);
      }
    }, 150);
  }

  rec.onresult = (event) => {
    let finalChunk = "";
    let interimChunk = "";
    for (let i = event.resultIndex; i < event.results.length; i++) {
      const txt = event.results[i][0].transcript;
      if (event.results[i].isFinal) finalChunk += txt + " ";
      else interimChunk += txt;
    }
    if (finalChunk.trim()) {
      committedText = (committedText + " " + finalChunk.trim()).trim();
      lastInterim = "";
    } else {
      lastInterim = interimChunk.trim();
    }
    const combined = (committedText + (lastInterim ? " " + lastInterim : "")).trim();
    els.lessonNotes.value = combined;
    if (state.activeLesson) {
      state.progress.notes = state.progress.notes || {};
      state.progress.notes[state.activeLesson.id] = combined;
    }
  };

  rec.onerror = (event) => {
    if (event.error === "not-allowed" || event.error === "service-not-allowed") {
      state.voiceActive = false;
      els.btnVoice.textContent = "🎙 Start Voice Notes";
      els.btnVoice.classList.remove("btn-recording");
      els.voiceStatus.textContent = `Microphone permission denied (${event.error}).`;
      return;
    }
    els.voiceStatus.textContent = `Voice stream notice (${event.error}); continuing smoothly...`;
  };

  rec.onend = () => {
    if (lastInterim) {
      committedText = (committedText + " " + lastInterim).trim();
      lastInterim = "";
      els.lessonNotes.value = committedText;
    }
    if (state.voiceActive) {
      scheduleRestart();
    } else {
      saveProgress();
    }
  };

  els.btnVoice.addEventListener("click", () => {
    if (!state.voiceActive) {
      committedText = els.lessonNotes.value.trim();
      lastInterim = "";
      state.voiceActive = true;
      els.btnVoice.textContent = "⏹ Stop Voice Notes";
      els.btnVoice.classList.add("btn-recording");
      els.voiceStatus.textContent = "Listening continuously... speak fast or pause freely.";
      try {
        rec.start();
      } catch (_e) {
        scheduleRestart();
      }
    } else {
      state.voiceActive = false;
      els.btnVoice.textContent = "🎙 Start Voice Notes";
      els.btnVoice.classList.remove("btn-recording");
      els.voiceStatus.textContent = "Voice notes saved.";
      try { rec.stop(); } catch (_e) {}
    }
  });
}

async function init() {
  if (localStorage.getItem("stackforge-theme") === "light") {
    document.body.classList.add("light-theme");
  }

  const [curRes, progRes] = await Promise.all([fetch("/api/curriculum"), fetch("/api/progress")]);
  const curData = await curRes.json();
  state.curriculum = curData.categories || [];
  state.progress = await progRes.json();
  state.progress.notes = state.progress.notes || {};
  state.progress.bookmarks = state.progress.bookmarks || [];

  updateProgressUI();
  renderSidebar();

  if (state.curriculum[0]?.lessons[0]) {
    selectLesson(state.curriculum[0].lessons[0], state.curriculum[0].title);
  }

  els.search.addEventListener("input", renderSidebar);
  els.tabLearn.addEventListener("click", () => switchTab("learn"));
  els.tabEnv.addEventListener("click", () => switchTab("env"));
  els.tabTools.addEventListener("click", () => switchTab("tools"));
  els.btnRun.addEventListener("click", runCodeLive);
  els.btnReset.addEventListener("click", () => {
    if (state.activeLesson) els.codeEditor.value = state.activeLesson.code;
  });

  els.btnTheme.addEventListener("click", () => {
    document.body.classList.toggle("light-theme");
    localStorage.setItem("stackforge-theme", document.body.classList.contains("light-theme") ? "light" : "dark");
  });

  els.btnComplete.addEventListener("click", () => {
    if (!state.activeLesson) return;
    const id = state.activeLesson.id;
    const idx = state.progress.completedIds.indexOf(id);
    if (idx === -1) state.progress.completedIds.push(id);
    else state.progress.completedIds.splice(idx, 1);
    els.btnComplete.textContent = idx === -1 ? "Completed ✓" : "Mark Completed";
    saveProgress();
  });

  els.btnBookmark.addEventListener("click", () => {
    if (!state.activeLesson) return;
    const id = state.activeLesson.id;
    state.progress.bookmarks = state.progress.bookmarks || [];
    const idx = state.progress.bookmarks.indexOf(id);
    if (idx === -1) state.progress.bookmarks.push(id);
    else state.progress.bookmarks.splice(idx, 1);
    els.btnBookmark.textContent = idx === -1 ? "★ Bookmarked" : "☆ Bookmark";
    saveProgress();
  });

  let notesTimer = null;
  els.lessonNotes.addEventListener("input", () => {
    if (!state.activeLesson) return;
    state.progress.notes[state.activeLesson.id] = els.lessonNotes.value;
    clearTimeout(notesTimer);
    notesTimer = setTimeout(saveProgress, 400);
  });

  els.btnReverify.addEventListener("click", async () => {
    els.btnReverify.disabled = true;
    els.btnReverify.textContent = "Verifying...";
    await fetch("/api/verify", { method: "POST" });
    await loadStatus();
    els.btnReverify.disabled = false;
    els.btnReverify.textContent = "Re-Verify All Tools";
  });

  els.btnScaffold.addEventListener("click", async () => {
    const name = els.scaffoldName.value.trim();
    const template = els.scaffoldTpl.value;
    const res = await fetch("/api/scaffold", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name, template }),
    });
    const data = await res.json();
    els.scaffoldResult.textContent = data.ok
      ? `Created: ${data.workspacePath}`
      : `Error: ${data.error}`;
  });

  document.querySelectorAll(".open-vscode").forEach((btn) => {
    btn.addEventListener("click", async () => {
      await fetch("/api/open-vscode", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ relativePath: btn.dataset.path }),
      });
    });
  });

  setupVoiceDictation();

  if ("serviceWorker" in navigator) {
    navigator.serviceWorker.register("/sw.js").catch(() => {});
  }
}

init();
