import type { Metadata } from "next"

export const metadata: Metadata = {
  title: "Privacy",
  description: "Hitbox sees every key you press, so it keeps counts, never text, and makes no network connections.",
}

const KEPT = [
  ["Counts", "How many words, slips, fixes, undos and backspaces, per day and per setting."],
  ["Your slip pattern", "Letter pairs like “typed w, meant e”, and how fast your real double letters are."],
  ["Hashes", "Fixes you undid, and unfamiliar words you’ve typed once or twice, kept as salted hashes rather than text."],
  ["Your words", "Words you’ve typed three times or restored twice, so you can see and remove them in Settings."],
] as const

export default function Privacy() {
  return (
    <article className="mx-auto max-w-3xl px-5 pt-16 sm:px-8">
      <h1 className="text-4xl sm:text-5xl">Privacy</h1>
      <p className="mt-5 text-xl text-muted-foreground">
        Hitbox sees every key you press. That only works if it never keeps what you type and never sends anything anywhere.
      </p>

      <h2 className="mt-12 text-2xl">What it keeps</h2>
      <dl className="mt-6 grid gap-x-8 gap-y-6 sm:grid-cols-2">
        {KEPT.map(([name, body]) => (
          <div key={name} className="grid content-start gap-1 border-t-2 border-mark pt-3">
            <dt className="font-bold">{name}</dt>
            <dd className="text-muted-foreground">{body}</dd>
          </div>
        ))}
      </dl>
      <p className="mt-6 text-muted-foreground">
        It all lives in one SQLite file in your Library folder, readable by you alone. Settings → Privacy shows where, exports it as
        JSON, and erases it.
      </p>

      <h2 className="mt-12 text-2xl">What it never does</h2>
      <ul className="mt-4 grid list-disc gap-3 pl-5 text-muted-foreground marker:text-mark">
        <li>Store the text you type. The word you’re typing, and the two before it, live in memory and are forgotten as you go.</li>
        <li>Connect to the network. There is no analytics, no crash reporting and no update check.</li>
        <li>See your passwords. macOS hides keys from every app while a password field has focus.</li>
        <li>Use an AI service. The models are small, built from public sentences, and run on your Mac.</li>
      </ul>

      <h2 className="mt-12 text-2xl">Why it needs Accessibility access</h2>
      <p className="mt-4 text-muted-foreground">
        Changing a key before an app sees it needs macOS’s Accessibility permission, the same one Karabiner-Elements and TextExpander
        use. You can switch it off any time in System Settings → Privacy &amp; Security → Accessibility, and Hitbox stops at once.
      </p>
      <p className="mt-4 text-muted-foreground">
        This website has no analytics either. It loads the demo’s model file and nothing else.
      </p>
    </article>
  )
}
