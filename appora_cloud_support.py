import json
import re

def inject_appora_cloud_support(html, appora_app_id, app_name="Your App", supabase_url=None, publishable_key=None):
    """Attach cloud helpers and an app-branded login panel."""
    config = json.dumps({
        "url": supabase_url,
        "key": publishable_key,
        "appId": appora_app_id,
        "appName": app_name or "Your App"
    })

    support_script = """
<!-- APPORA CLOUD START -->
<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>
<script>
(() => {
  const config = __APPORA_CONFIG__;
  if (!window.supabase || !window.supabase.createClient) {
    console.error("APPORA cloud library could not load.");
    document.addEventListener("DOMContentLoaded", () => {
      const blocked = document.createElement("div");
      blocked.style.cssText = "position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:24px;background:#071329;color:#fff;font:16px Arial,sans-serif;text-align:center";
      blocked.textContent = "APPORA secure login could not load. Please check your internet connection and refresh this app.";
      document.body.appendChild(blocked);
    });
    return;
  }

  const client = window.supabase.createClient(config.url, config.key, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true
    }
  });

  // Durable, account-scoped local storage. Cloud sync is best-effort and never
  // blocks local CRUD. A successful save means IndexedDB committed the change.
  const DB_NAME = "appora_offline_v1";
  const DB_VERSION = 1;
  const RECORDS = "records";
  const OUTBOX = "outbox";
  let dbPromise;

  function openLocalDb() {
    if (!("indexedDB" in window)) {
      return Promise.reject(new Error("This browser does not support offline storage."));
    }
    if (!dbPromise) {
      dbPromise = new Promise((resolve, reject) => {
        const request = indexedDB.open(DB_NAME, DB_VERSION);
        request.onupgradeneeded = () => {
          const db = request.result;
          if (!db.objectStoreNames.contains(RECORDS)) {
            db.createObjectStore(RECORDS, { keyPath: "scope_key" });
          }
          if (!db.objectStoreNames.contains(OUTBOX)) {
            db.createObjectStore(OUTBOX, { keyPath: "scope_key" });
          }
        };
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error || new Error("Could not open local database."));
      });
    }
    return dbPromise;
  }

  async function idbRequest(storeName, mode, operation) {
    const db = await openLocalDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, mode);
      const store = tx.objectStore(storeName);
      let request;
      try { request = operation(store); } catch (error) { reject(error); return; }
      let result;
      if (request) {
        request.onsuccess = () => { result = request.result; };
        request.onerror = () => reject(request.error || new Error("Local storage operation failed."));
      }
      tx.oncomplete = () => resolve(result);
      tx.onerror = () => reject(tx.error || new Error("Local storage transaction failed."));
      tx.onabort = () => reject(tx.error || new Error("Local storage transaction was aborted."));
    });
  }

  async function cachedUser() {
    const result = await client.auth.getSession();
    if (result.error) throw result.error;
    return result.data.session && result.data.session.user
      ? result.data.session.user
      : null;
  }

  async function requireUser() {
    const user = await cachedUser();
    if (!user) throw new Error("Please log in while connected to the internet before using this app offline.");
    return user;
  }

  function recordScope(userId, recordKey) {
    return config.appId + ":" + userId + ":" + String(recordKey);
  }

  async function getAllFrom(storeName) {
    return idbRequest(storeName, "readonly", (store) => store.getAll());
  }

  async function syncPending(userId) {
    if (!navigator.onLine) return { synced: 0, pending: true };
    const verified = await client.auth.getUser();
    if (verified.error) throw verified.error;
    if (!verified.data.user || verified.data.user.id !== userId) {
      throw new Error("Your online session could not be verified. Local data is still safe.");
    }

    const prefix = config.appId + ":" + userId + ":";
    const pending = (await getAllFrom(OUTBOX)).filter((item) => item.scope_key.startsWith(prefix));
    let synced = 0;

    for (const item of pending) {
      if (item.operation === "delete") {
        const result = await client.from("appora_app_data").delete()
          .eq("app_id", config.appId)
          .eq("user_id", userId)
          .eq("record_key", item.record_key);
        if (result.error) throw result.error;
      } else {
        const result = await client.from("appora_app_data").upsert({
          app_id: config.appId,
          user_id: userId,
          record_key: item.record_key,
          record_data: item.record_data,
          updated_at: item.updated_at
        }, { onConflict: "app_id,user_id,record_key" });
        if (result.error) throw result.error;
      }

      await idbRequest(OUTBOX, "readwrite", (store) => store.delete(item.scope_key));
      if (item.operation !== "delete") {
        const current = await idbRequest(RECORDS, "readonly", (store) => store.get(item.scope_key));
        if (current) {
          current.pending = false;
          await idbRequest(RECORDS, "readwrite", (store) => store.put(current));
        }
      }
      synced += 1;
    }
    return { synced, pending: false };
  }

  async function refreshFromCloud(userId) {
    if (!navigator.onLine) return;
    await syncPending(userId);
    const result = await client.from("appora_app_data")
      .select("record_key,record_data,created_at,updated_at")
      .eq("app_id", config.appId)
      .eq("user_id", userId)
      .order("created_at", { ascending: true });
    if (result.error) throw result.error;

    for (const row of (result.data || [])) {
      const scopeKey = recordScope(userId, row.record_key);
      const queued = await idbRequest(OUTBOX, "readonly", (store) => store.get(scopeKey));
      if (queued) continue;
      await idbRequest(RECORDS, "readwrite", (store) => store.put({
        scope_key: scopeKey,
        user_id: userId,
        record_key: row.record_key,
        record_data: row.record_data,
        created_at: row.created_at,
        updated_at: row.updated_at,
        pending: false
      }));
    }
  }

  window.APPORA = {
    appId: config.appId,
    client,
    auth: {
      signUp: (email, password) => client.auth.signUp({
        email,
        password,
        options: { data: { account_type: "generated_app_user", appora_app_id: config.appId } }
      }),
      signIn: (email, password) => client.auth.signInWithPassword({ email, password }),
      resetPassword: (email) => {
        const pageUrl = window.location.href.split("#")[0];
        const options = /^https?:\/\//i.test(pageUrl) ? { redirectTo: pageUrl } : {};
        return client.auth.resetPasswordForEmail(email, options);
      },
      updatePassword: (password) => client.auth.updateUser({ password }),
      signOut: () => client.auth.signOut(),
      getUser: async () => {
        const localUser = await cachedUser();
        if (!localUser) return null;
        if (!navigator.onLine) return localUser;
        try {
          const result = await client.auth.getUser();
          if (result.error) return localUser;
          return result.data.user || localUser;
        } catch (_error) {
          return localUser;
        }
      },
      onChange: (callback) => client.auth.onAuthStateChange(callback)
    },
    data: {
      list: async () => {
        const user = await requireUser();
        if (navigator.onLine) {
          try { await refreshFromCloud(user.id); } catch (error) {
            console.warn("APPORA cloud sync paused; showing local data.", error);
          }
        }
        const prefix = config.appId + ":" + user.id + ":";
        const rows = (await getAllFrom(RECORDS))
          .filter((item) => item.scope_key.startsWith(prefix))
          .map((item) => ({
            record_key: item.record_key,
            record_data: item.record_data,
            created_at: item.created_at,
            updated_at: item.updated_at,
            _appora_pending_sync: Boolean(item.pending)
          }));
        return rows.sort((a, b) => String(a.created_at).localeCompare(String(b.created_at)));
      },
      save: async (recordKey, recordData) => {
        const user = await requireUser();
        if (recordKey === undefined || recordKey === null || String(recordKey) === "") {
          throw new Error("A record key is required.");
        }
        const key = String(recordKey);
        const scopeKey = recordScope(user.id, key);
        const now = new Date().toISOString();
        const existing = await idbRequest(RECORDS, "readonly", (store) => store.get(scopeKey));
        const row = {
          scope_key: scopeKey,
          user_id: user.id,
          record_key: key,
          record_data: recordData,
          created_at: existing ? existing.created_at : now,
          updated_at: now,
          pending: true
        };
        await idbRequest(RECORDS, "readwrite", (store) => store.put(row));
        await idbRequest(OUTBOX, "readwrite", (store) => store.put({
          scope_key: scopeKey,
          operation: "save",
          record_key: key,
          record_data: recordData,
          updated_at: now
        }));
        if (navigator.onLine) {
          try { await syncPending(user.id); } catch (error) {
            console.warn("APPORA local save complete; cloud sync will retry.", error);
          }
        }
        return true;
      },
      remove: async (recordKey) => {
        const user = await requireUser();
        const key = String(recordKey);
        const scopeKey = recordScope(user.id, key);
        const now = new Date().toISOString();
        await idbRequest(RECORDS, "readwrite", (store) => store.delete(scopeKey));
        await idbRequest(OUTBOX, "readwrite", (store) => store.put({
          scope_key: scopeKey,
          operation: "delete",
          record_key: key,
          updated_at: now
        }));
        if (navigator.onLine) {
          try { await syncPending(user.id); } catch (error) {
            console.warn("APPORA local delete complete; cloud sync will retry.", error);
          }
        }
        return true;
      }
    },
    sync: async () => {
      const user = await requireUser();
      return syncPending(user.id);
    },
    status: async () => {
      const user = await requireUser();
      const prefix = config.appId + ":" + user.id + ":";
      const pending = (await getAllFrom(OUTBOX)).filter((item) => item.scope_key.startsWith(prefix)).length;
      return { online: navigator.onLine, pending, mode: navigator.onLine ? "online" : "offline" };
    }
  };

  window.addEventListener("online", async () => {
    try {
      const user = await cachedUser();
      if (user) await syncPending(user.id);
    } catch (error) {
      console.warn("APPORA sync will retry later.", error);
    }
  });

  // A built-in login gate protects every generated app, even if its AI-created
  // business interface does not implement its own authentication screen.
  document.addEventListener("DOMContentLoaded", async () => {
    const gate = document.createElement("div");
    gate.id = "appora-auth-gate";
    gate.innerHTML = `
      <style>
        #appora-auth-gate{position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:18px;background:rgba(7,15,32,.97);font-family:Arial,sans-serif;box-sizing:border-box}
        #appora-auth-gate *{box-sizing:border-box}
        #appora-auth-gate .appora-auth-card{width:min(100%,420px);padding:26px;border-radius:18px;background:#fff;color:#172033;box-shadow:0 20px 60px rgba(0,0,0,.35)}
        #appora-auth-gate h2{margin:0 0 8px;font-size:25px}
        #appora-auth-gate p{margin:0 0 18px;color:#5b6475}
        #appora-auth-gate label{display:block;margin:12px 0 5px;font-weight:600;font-size:14px}
        #appora-auth-gate input{width:100%;padding:12px;border:1px solid #cbd5e1;border-radius:9px;font-size:16px}
        #appora-auth-gate button{width:100%;margin-top:12px;padding:12px;border:0;border-radius:9px;background:#2563eb;color:#fff;font-weight:700;font-size:15px;cursor:pointer}
        #appora-auth-gate .appora-auth-secondary{background:#0f766e}
        #appora-auth-gate #appora-auth-status{min-height:22px;margin-top:12px;color:#b45309;font-size:14px}
        #appora-logout{position:fixed;right:14px;top:14px;z-index:2147483646;border:0;border-radius:999px;padding:10px 14px;background:#172033;color:#fff;font-weight:700;cursor:pointer;display:none}
      </style>
      <div class="appora-auth-card">
        <h2>Login to Your App</h2>
        <p>Your business data is private to your account.</p>
        <form id="appora-login-form">
          <label for="appora-login-email">Email</label>
          <input id="appora-login-email" type="email" autocomplete="email" required>
          <label for="appora-login-password">Password</label>
          <input id="appora-login-password" type="password" autocomplete="current-password" required>
          <button type="submit">Login</button>
        </form>
        <button id="appora-forgot-toggle" type="button" class="appora-auth-secondary">Forgot Password?</button>
        <form id="appora-reset-form" style="display:none">
          <label for="appora-reset-email">Account Email</label>
          <input id="appora-reset-email" type="email" autocomplete="email" required>
          <button type="submit">Send Password Reset Link</button>
        </form>
        <form id="appora-update-password-form" style="display:none">
          <label for="appora-new-password">New Password</label>
          <input id="appora-new-password" type="password" minlength="8" autocomplete="new-password" required>
          <label for="appora-confirm-password">Confirm New Password</label>
          <input id="appora-confirm-password" type="password" minlength="8" autocomplete="new-password" required>
          <button type="submit">Update Password</button>
        </form>
        <div style="margin-top:20px;font-weight:700">New user? Create an account</div>
        <form id="appora-signup-form">
          <label for="appora-signup-email">Email</label>
          <input id="appora-signup-email" type="email" autocomplete="email" required>
          <label for="appora-signup-password">Create password</label>
          <input id="appora-signup-password" type="password" minlength="6" autocomplete="new-password" required>
          <button class="appora-auth-secondary" type="submit">Create Account</button>
        </form>
        <div id="appora-auth-status" role="status" aria-live="polite"></div>
      </div>`;
    document.body.appendChild(gate);

    // Give every generated app its own recognizable login-panel heading.
    const safeAppName = String(config.appName || "Your App");
    gate.querySelector(".appora-auth-card h2").textContent = "Welcome to " + safeAppName;
    gate.querySelector(".appora-auth-card > p").textContent =
      "Sign in to continue to " + safeAppName + ". Your account data is protected.";

    const logout = document.createElement("button");
    logout.id = "appora-logout";
    logout.type = "button";
    logout.textContent = "Log out";
    document.body.appendChild(logout);

    const status = gate.querySelector("#appora-auth-status");
    const setSignedIn = (signedIn) => {
      gate.style.display = signedIn ? "none" : "flex";
      logout.style.display = signedIn ? "block" : "none";
    };

    gate.querySelector("#appora-forgot-toggle").addEventListener("click", () => {
      const resetForm = gate.querySelector("#appora-reset-form");
      resetForm.style.display = resetForm.style.display === "none" ? "block" : "none";
      gate.querySelector("#appora-update-password-form").style.display = "none";
      const loginEmail = gate.querySelector("#appora-login-email").value.trim();
      if (loginEmail) gate.querySelector("#appora-reset-email").value = loginEmail;
      status.textContent = "Enter the email used for this account.";
    });

    gate.querySelector("#appora-reset-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const email = gate.querySelector("#appora-reset-email").value.trim();
      status.textContent = "Sending password reset link...";
      try {
        const result = await window.APPORA.auth.resetPassword(email);
        status.textContent = result.error
          ? result.error.message
          : "If this email has an account, a password reset link has been sent. Check your inbox and spam folder.";
      } catch (error) {
        status.textContent = error.message || "Could not send the reset link. Please try again.";
      }
    });

    gate.querySelector("#appora-update-password-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const password = gate.querySelector("#appora-new-password").value;
      const confirmPassword = gate.querySelector("#appora-confirm-password").value;
      if (password.length < 8) {
        status.textContent = "Password must be at least 8 characters.";
        return;
      }
      if (password !== confirmPassword) {
        status.textContent = "Passwords do not match.";
        return;
      }
      status.textContent = "Updating password...";
      try {
        const result = await window.APPORA.auth.updatePassword(password);
        if (result.error) {
          status.textContent = result.error.message;
        } else {
          status.textContent = "Password updated successfully. You can now continue using the app.";
          gate.querySelector("#appora-update-password-form").style.display = "none";
          gate.querySelector("#appora-login-form").style.display = "block";
          gate.querySelector("#appora-signup-form").style.display = "block";
          gate.querySelector("#appora-forgot-toggle").style.display = "block";
        }
      } catch (error) {
        status.textContent = error.message || "Password update failed. Please try again.";
      }
    });

    gate.querySelector("#appora-login-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Logging in...";
      const email = gate.querySelector("#appora-login-email").value.trim();
      const password = gate.querySelector("#appora-login-password").value;
      try {
        const result = await window.APPORA.auth.signIn(email, password);
        status.textContent = result.error ? result.error.message : "Login successful.";
      } catch (error) {
        status.textContent = error.message || "Login failed. Please try again.";
      }
    });

    gate.querySelector("#appora-signup-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Creating account...";
      const email = gate.querySelector("#appora-signup-email").value.trim();
      const password = gate.querySelector("#appora-signup-password").value;
      try {
        const result = await window.APPORA.auth.signUp(email, password);
        if (result.error) {
          status.textContent = result.error.message;
        } else if (!result.data.session) {
          status.textContent = "Account created. Please confirm your email, then log in here.";
        } else {
          status.textContent = "Account created successfully.";
        }
      } catch (error) {
        status.textContent = error.message || "Account creation failed. Please try again.";
      }
    });

    logout.addEventListener("click", async () => {
      const result = await window.APPORA.auth.signOut();
      if (result.error) window.alert(result.error.message);
    });

    client.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY" && session) {
        gate.style.display = "flex";
        logout.style.display = "none";
        gate.querySelector("#appora-login-form").style.display = "none";
        gate.querySelector("#appora-signup-form").style.display = "none";
        gate.querySelector("#appora-forgot-toggle").style.display = "none";
        gate.querySelector("#appora-reset-form").style.display = "none";
        gate.querySelector("#appora-update-password-form").style.display = "block";
        status.textContent = "Choose a new password for your account.";
        return;
      }
      setSignedIn(Boolean(session && session.user));
    });
    try {
      const user = await window.APPORA.auth.getUser();
      setSignedIn(Boolean(user));
    } catch (_error) {
      setSignedIn(false);
    }
  });
  // Automatically add APPORA AI attribution to every generated app.
  // Skip insertion when the app already contains this exact branding text.
  document.addEventListener("DOMContentLoaded", () => {
    const hasBranding = Array.from(document.querySelectorAll("body *")).some((element) => {
      return element.children.length === 0 &&
        /powered by appora ai/i.test(element.textContent || "");
    });
    if (hasBranding) return;

    const footer = document.createElement("div");
    footer.id = "appora-powered-by";
    footer.textContent = "Powered by APPORA AI";
    footer.style.cssText = "box-sizing:border-box;width:100%;margin:24px 0 0;padding:14px 12px;text-align:center;color:#8793a8;font:600 12px/1.5 Arial,sans-serif;letter-spacing:.3px;background:transparent;";
    document.body.appendChild(footer);
  });
})();
</script>
<!-- APPORA CLOUD END -->
""".replace("__APPORA_CONFIG__", config)

    # Replace an older injected block if an existing app is edited again.
    html = re.sub(
        r"<!-- APPORA CLOUD START -->.*?<!-- APPORA CLOUD END -->",
        "",
        html,
        flags=re.IGNORECASE | re.DOTALL
    )
    if re.search(r"</head\s*>", html, flags=re.IGNORECASE):
        return re.sub(
            r"</head\s*>",
            lambda match: support_script + chr(10) + match.group(0),
            html,
            count=1,
            flags=re.IGNORECASE
        )
    return re.sub(
        r"</body\s*>",
        lambda match: support_script + chr(10) + match.group(0),
        html,
        count=1,
        flags=re.IGNORECASE
    )


# -------------------------------
# PER-USER GENERATION LOCK
# -------------------------------

@st.cache_resource