import type { Metadata } from "next"
import { Download } from "lucide-react"
import { buttonVariants } from "@/components/ui/button"
import { Kbd, KbdGroup } from "@/components/ui/kbd"
import { KeyMark } from "@/components/key-mark"
import { SITE } from "@/lib/site"

export const metadata: Metadata = {
  title: "Download",
  description: `Download Hitbox ${SITE.version} for Mac: a menu bar app that fixes typing slips, free and open source.`,
}

const STEPS = [
  { title: "Move it to Applications", body: "Unzip the download and drag Hitbox into your Applications folder." },
  {
    title: "Open it once from Settings",
    body: "This build isn’t notarized by Apple yet, so macOS stops the first launch. Open System Settings → Privacy & Security, scroll down, and choose Open Anyway next to Hitbox.",
  },
  {
    title: "Allow Accessibility",
    body: "Hitbox explains why, then sends you to System Settings → Privacy & Security → Accessibility. Switch Hitbox on.",
  },
  {
    title: "Type as usual",
    body: "It starts by watching. Check the menu bar now and then to see what it would have fixed.",
  },
]

export default function DownloadPage() {
  return (
    <article className="mx-auto max-w-3xl px-5 pt-16 sm:px-8">
      <div className="rounded-2xl bg-card p-2 shadow-float">
        <div className="grid gap-6 rounded-lg border border-border/60 p-6 sm:grid-cols-[auto_1fr] sm:p-8">
          <KeyMark className="size-16" />
          <div className="grid gap-3">
            <h1 className="text-3xl sm:text-4xl">Hitbox for Mac</h1>
            <p className="text-muted-foreground">
              Version {SITE.version}. macOS 14 or later, Apple silicon and Intel. A 10&nbsp;MB download.
            </p>
            <div className="flex flex-wrap gap-3 pt-2">
              <a href={SITE.download} className={buttonVariants({ size: "lg" })}>
                <Download aria-hidden="true" />
                Download Hitbox {SITE.version}
              </a>
              <a href={`${SITE.repo}/releases`} className={buttonVariants({ size: "lg", variant: "outline" })}>
                All releases
              </a>
            </div>
          </div>
        </div>
      </div>

      <h2 className="mt-14 text-2xl">Installing</h2>
      <ol className="mt-6 grid gap-4">
        {STEPS.map((s, i) => (
          <li key={s.title} className="grid grid-cols-[2.25rem_1fr] gap-4">
            <span
              aria-hidden="true"
              className="grid size-9 place-items-center rounded-md bg-card font-mono font-bold shadow-border"
            >
              {i + 1}
            </span>
            <div className="grid gap-1">
              <h3 className="text-lg">{s.title}</h3>
              <p className="text-muted-foreground">{s.body}</p>
            </div>
          </li>
        ))}
      </ol>

      <h2 className="mt-14 text-2xl">Good to know</h2>
      <ul className="mt-4 grid list-disc gap-3 pl-5 text-muted-foreground marker:text-mark">
        <li>
          <KbdGroup>
            <Kbd>⌃</Kbd>
            <Kbd>⌥</Kbd>
            <Kbd>⌘</Kbd>
            <Kbd>K</Kbd>
          </KbdGroup>{" "}
          pauses and resumes it anywhere.
        </li>
        <li>v1 knows the MacBook US keyboard and other English QWERTY layouts. With any other layout selected, it stays off.</li>
        <li>It keeps the Accessibility permission across updates only when each build is signed by the same developer.</li>
        <li>
          To remove it, quit it from the menu bar and drag it to the Bin. Its numbers are in ~/Library/Application Support/Hitbox.
        </li>
      </ul>
    </article>
  )
}
