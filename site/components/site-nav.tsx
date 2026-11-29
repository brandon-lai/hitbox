"use client"

import Link from "next/link"
import { usePathname } from "next/navigation"
import { buttonVariants } from "@/components/ui/button"
import { KeyMark } from "@/components/key-mark"
import { cn } from "@/lib/utils"

const LINKS = [
  { href: "/test", label: "Typing test" },
  { href: "/how-it-works", label: "How it works" },
  { href: "/benchmark", label: "Benchmark" },
  { href: "/privacy", label: "Privacy", wide: true },
]

export function SiteNav() {
  const path = usePathname()
  return (
    <header className="sticky top-0 z-40 border-b border-border/70 bg-background/95 backdrop-blur-sm">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center gap-x-4 px-5 sm:h-16 sm:flex-nowrap sm:px-8">
        <Link href="/" className="flex min-h-14 items-center gap-2 rounded-md text-lg font-bold sm:min-h-10" aria-label="Hitbox home">
          <KeyMark className="size-6" />
          hitbox
        </Link>
        <Link href="/download" className={cn(buttonVariants({ size: "sm" }), "ml-auto sm:order-last sm:ml-2")}>
          Download
        </Link>
        <nav aria-label="Main" className="-mx-2 flex w-[calc(100%+1rem)] items-center pb-2 sm:mx-0 sm:ml-auto sm:w-auto sm:gap-1 sm:pb-0">
          {LINKS.map((l) => (
            <Link
              key={l.href}
              href={l.href}
              aria-current={path === l.href ? "page" : undefined}
              className={cn(
                "inline-flex min-h-10 items-center rounded-md px-2 text-[0.9375rem] sm:px-3 whitespace-nowrap text-muted-foreground transition-[color,background-color] duration-150 ease-out hover:bg-secondary hover:text-foreground aria-[current=page]:text-foreground aria-[current=page]:underline aria-[current=page]:decoration-mark aria-[current=page]:decoration-2 aria-[current=page]:underline-offset-8",
                // The narrowest phones keep Privacy in the footer, so the rest fit on one row.
                l.wide && "max-[375px]:hidden",
              )}
            >
              {l.label}
            </Link>
          ))}
        </nav>
      </div>
    </header>
  )
}
