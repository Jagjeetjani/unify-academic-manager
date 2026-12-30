import { KeyRound, RefreshCw, ExternalLink } from 'lucide-react';

interface SetupBannerProps {
  projectId: string;
  serviceAccountPath: string;
  error: string | null;
  onRetry: () => void;
  busy: boolean;
}

export function SetupBanner({
  projectId,
  serviceAccountPath,
  error,
  onRetry,
  busy,
}: SetupBannerProps) {
  return (
    <div className="mb-6 rounded-2xl border border-amber-500/30 bg-[#141418] p-5">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex items-start gap-3">
          <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-amber-500/15 text-amber-400">
            <KeyRound className="h-5 w-5" />
          </div>
          <div>
            <div className="flex items-center gap-2">
              <h2 className="text-base font-semibold text-white">
                Connect Firebase Admin Key
              </h2>
              <span className="rounded-full bg-amber-500/15 px-2.5 py-0.5 text-xs font-medium text-amber-300">
                Setup required
              </span>
            </div>
            <p className="mt-1 text-sm text-zinc-400">
              Drop a local Firebase Admin service account JSON key for{' '}
              <code className="rounded bg-white/5 px-1.5 py-0.5 text-zinc-200">{projectId}</code>{' '}
              to enable live Remote Config publishing and FCM topic broadcasts. It stays strictly
              git-ignored on this laptop.
            </p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          <a
            href={`https://console.firebase.google.com/project/${projectId}/settings/serviceaccounts/adminsdk`}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-1.5 rounded-lg border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-zinc-200 hover:bg-white/10"
          >
            Open Console <ExternalLink className="h-3.5 w-3.5" />
          </a>
          <button
            onClick={onRetry}
            disabled={busy}
            className="inline-flex items-center gap-1.5 rounded-lg bg-[#0A84FF] px-3 py-2 text-xs font-semibold text-white hover:bg-[#0070e0] disabled:opacity-50"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${busy ? 'animate-spin' : ''}`} />
            Retry Connection
          </button>
        </div>
      </div>

      <ol className="mt-4 grid gap-3 text-xs text-zinc-300 md:grid-cols-3">
        <li className="rounded-xl border border-white/8 bg-[#0A0A0C] p-3">
          <span className="font-semibold text-[#0A84FF]">Step 1.</span> In Firebase Console, open{' '}
          <strong className="text-white">Project Settings → Service accounts</strong>.
        </li>
        <li className="rounded-xl border border-white/8 bg-[#0A0A0C] p-3">
          <span className="font-semibold text-[#0A84FF]">Step 2.</span> Click{' '}
          <strong className="text-white">Generate new private key</strong> (Node.js) to download
          the JSON file.
        </li>
        <li className="rounded-xl border border-white/8 bg-[#0A0A0C] p-3">
          <span className="font-semibold text-[#0A84FF]">Step 3.</span> Rename and save it to{' '}
          <code className="break-all text-emerald-300">{serviceAccountPath}</code>, then click{' '}
          <strong className="text-white">Retry Connection</strong>.
        </li>
      </ol>

      {error && (
        <p className="mt-3 rounded-lg border border-red-500/25 bg-red-500/10 px-3 py-2 text-xs text-red-300">
          {error}
        </p>
      )}
    </div>
  );
}
