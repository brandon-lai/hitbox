import type { Metadata, Viewport } from "next"
import { Atkinson_Hyperlegible_Mono, Atkinson_Hyperlegible_Next } from "next/font/google"
import Link from "next/link"
import "./globals.css"
import { SiteNav } from "@/components/site-nav"
import { KeyMark } from "@/components/key-mark"
import { SITE } from "@/lib/site"

// A face designed so similar letters can't be mistaken for each other, for a tool about telling keys apart.
const sans = Atkinson_Hyperlegible_Next({
  subsets: ["latin"],
  weight: ["400", "700"],
  variable: "--font-sans",
  display: "swap",
  // next/font has no metrics for these faces to size a stand-in, so name the stand-ins instead.
  adjustFontFallback: false,
  fallback: ["system-ui", "sans-serif"],
})
const mono = Atkinson_Hyperlegible_Mono({
  subsets: ["latin"],
  weight: ["400", "700"],
  variable: "--font-mono",
  display: "swap",
  adjustFontFallback: false,
  fallback: ["ui-monospace", "SFMono-Regular", "Menlo", "Consolas"],
})

export const metadata: Metadata = {
  metadataBase: new URL(SITE.url),
  title: { default: "Hitbox: careful fixes for slipped keys on a Mac", template: "%s · Hitbox" },
  description:
    "A Mac menu bar app that reads each key you press with its neighbours and quietly puts back the word you meant. Free, open source, and nothing leaves your Mac.",
  openGraph: { type: "website", siteName: "Hitbox", url: SITE.url },
  twitter: { card: "summary_large_image" },
}

export const viewport: Viewport = {
  themeColor: "#f6fafd",
  colorScheme: "light",
}

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" className={`${sans.variable} ${mono.variable} antialiased`}>
      <body className="min-h-svh">
        <a
          href="#main"
          className="sr-only rounded-md bg-card px-4 py-2 font-bold shadow-float focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-50"
        >
          Skip to content
        </a>
        <SiteNav />
        <main id="main" tabIndex={-1} className="outline-none">
          {children}
        </main>
        <footer className="mt-24 border-t border-border">
          <div className="mx-auto grid max-w-6xl gap-8 px-5 py-12 sm:px-8 md:grid-cols-[1fr_auto]">
            <div className="grid max-w-xl gap-3 text-sm text-muted-foreground">
              <p className="flex items-center gap-2 font-bold text-foreground">
                <KeyMark className="size-5" /> Hitbox
              </p>
              <p>
                Free and open source under the Apache License 2.0. Language models built from{" "}
                <a className="text-link underline" href="https://tatoeba.org">
                  Tatoeba
                </a>{" "}
                sentences (CC BY 2.0 FR). Benchmarked on the{" "}
                <a className="text-link underline" href="https://userinterfaces.aalto.fi/136Mkeystrokes/">
                  Aalto 136M Keystrokes
                </a>{" "}
                dataset (Dhakal et al., CHI 2018): half of it chose the settings, the other half only measures them.
              </p>
            </div>
            <nav aria-label="Footer" className="grid content-start gap-2 text-sm">
              <Link className="text-link underline" href="/test">
                Typing test
              </Link>
              <Link className="text-link underline" href="/how-it-works">
                How it works
              </Link>
              <Link className="text-link underline" href="/benchmark">
                Benchmark
              </Link>
              <Link className="text-link underline" href="/privacy">
                Privacy
              </Link>
              <a className="text-link underline" href={SITE.repo}>
                Source on GitHub
              </a>
            </nav>
          </div>
        </footer>
      </body>
    </html>
  )
}
