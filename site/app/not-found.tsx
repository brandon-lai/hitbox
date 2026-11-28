import Link from "next/link"
import { buttonVariants } from "@/components/ui/button"
import { ProofMark } from "@/components/proof-mark"

export default function NotFound() {
  return (
    <section className="mx-auto grid max-w-2xl justify-items-start gap-5 px-5 pt-24 sm:px-8">
      <ProofMark kind="swap" className="h-10 w-16" />
      <h1 className="text-4xl sm:text-5xl">Pgae not fuond</h1>
      <p className="text-xl text-muted-foreground">
        Hitbox would fix that heading. It can’t fix the link.
      </p>
      <Link href="/" className={buttonVariants({ size: "lg" })}>
        Back to the start
      </Link>
    </section>
  )
}
