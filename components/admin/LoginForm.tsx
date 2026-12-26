"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useAdminT } from "@/components/admin/AdminI18n";

export function LoginForm({ needsCode }: { needsCode: boolean }) {
  const router = useRouter();
  const { t } = useAdminT();
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = await fetch("/api/admin/login", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ password, code }),
      });
      const body = await res.json();
      if (!res.ok || !body.ok) {
        setError(res.status === 401 ? needsCode ? t("Wrong password or code.") : t("Wrong password.")
          : res.status === 429 ? t("Too many attempts. Wait a few minutes and try again.")
          : t("Sign-in failed."));
        return;
      }
      router.replace("/admin");
      router.refresh();
    } catch {
      setError(t("Could not reach the server."));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form onSubmit={submit} className="mt-8">
      <label className="block">
        <span className="label text-ivory/40">{t("Password")}</span>
        <input
          type="password"
          value={password}
          autoFocus
          autoComplete="current-password"
          onChange={(e) => setPassword(e.target.value)}
          className="w-full border-b border-ivory/15 bg-transparent py-3 text-ivory outline-none transition-colors duration-300 focus:border-champagne"
        />
      </label>

      {needsCode && (
        <label className="mt-6 block">
          <span className="label text-ivory/40">{t("Code from the authenticator app")}</span>
          <input
            type="text"
            inputMode="numeric"
            autoComplete="one-time-code"
            maxLength={7}
            value={code}
            onChange={(e) => setCode(e.target.value.replace(/[^\d ]/g, ""))}
            className="w-full border-b border-ivory/15 bg-transparent py-3 tracking-[0.3em] text-ivory outline-none transition-colors duration-300 focus:border-champagne"
          />
        </label>
      )}

      {error && <p role="alert" className="label mt-4 text-champagne">{error}</p>}

      <button
        type="submit"
        disabled={busy || !password || (needsCode && code.replace(/ /g, "").length !== 6)}
        className="label-lg mt-7 w-full bg-ivory px-6 py-4 text-ink transition-colors duration-500 hover:bg-champagne disabled:opacity-40"
      >
        {busy ? t("Signing in…") : t("Sign in")}
      </button>
    </form>
  );
}
