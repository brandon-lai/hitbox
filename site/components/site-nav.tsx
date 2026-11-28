"use client"

import Link from "next/link"
import { usePathname } from "next/navigation"
import { buttonVariants } from "@/components/ui/button"
import { KeyMark } from "@/components/key-mark"
import { cn } from "@/lib/utils"

const LINKS = [
  { href: "/how-it-works", label: "How it works" },
  { href: "/benchmark", label: "Benchmark" },
  { href: "/privacy", label: "Privacy" },
]

export function SiteNav() {
  const path = usePathname()
  return (
    <header className="sticky top-0 z-40 border-b border-border/70 bg-background/95 backdrop-blur-sm">
      <div className="mx-auto flex h-16 max-w-6xl items-center gap-4 px-5 sm:px-8">
        <Link href="/" className="flex min-h-10 items-center gap-2 rounded-md text-lg font-bold" aria-label="Hitbox home">
          <KeyMark className="size-6" />
          hitbox
        </Link>
        <nav aria-label="Main" className="ml-auto flex items-center gap-1">
          {LINKS.map((l) => (
            <Link
              key={l.href}
              href={l.href}
              aria-current={path === l.href ? "page" : undefined}
              className={cn(
                "hidden min-h-10 items-center rounded-md px-3 text-[0.9375rem] text-muted-foreground transition-[color,background-color] duration-150 ease-out hover:bg-secondary hover:text-foreground aria-[current=page]:text-foreground aria-[current=page]:underline aria-[current=page]:decoration-mark aria-[current=page]:decoration-2 aria-[current=page]:underline-offset-8 sm:inline-flex",
              )}
            >
              {l.label}
            </Link>
          ))}
          <Link href="/download" className={cn(buttonVariants({ size: "sm" }), "ml-2")}>
            Download
          </Link>
        </nav>
      </div>
    </header>
  )
}
