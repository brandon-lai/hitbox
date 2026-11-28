import { Button as ButtonPrimitive } from "@base-ui/react/button"
import { cva, type VariantProps } from "class-variance-authority"
import { cn } from "cn"

// Hitbox: named 150ms transitions instead of transition-all, a 0.96 press (never when disabled, only
// without reduced motion), solid hover steps instead of /80 fills, a crisp outline focus ring, and
// keycap-sized targets with 2px less padding on a leading icon's side.
const buttonVariants = cva(
  "group/button inline-flex shrink-0 items-center justify-center rounded-md border border-transparent bg-clip-padding font-bold whitespace-nowrap no-underline transition-[background-color,color,box-shadow,scale] duration-150 ease-out select-none focus-visible:outline-2 focus-visible:outline-solid focus-visible:outline-offset-2 focus-visible:outline-ring motion-safe:not-disabled:not-data-disabled:not-aria-[haspopup]:active:scale-[0.96] disabled:pointer-events-none disabled:opacity-50 aria-invalid:border-destructive [&_svg]:pointer-events-none [&_svg]:shrink-0 [&_svg:not([class*='size-'])]:size-[1.1em]",
  {
    variants: {
      variant: {
        default: "bg-primary text-primary-foreground shadow-key hover:bg-primary-hover",
        outline: "bg-card text-foreground shadow-border hover:bg-secondary hover:shadow-border-hover aria-expanded:bg-secondary",
        secondary: "bg-secondary text-secondary-foreground hover:bg-secondary-hover aria-expanded:bg-secondary-hover",
        ghost: "text-foreground hover:bg-secondary aria-expanded:bg-secondary",
        destructive: "bg-destructive text-primary-foreground hover:bg-destructive-hover",
        link: "px-0! text-link underline-offset-4 hover:underline",
      },
      size: {
        default: "min-h-10 gap-2 px-4 text-[0.9375rem] has-[>svg:first-child]:ps-3.5",
        xs: "h-7 gap-1 px-2 text-xs",
        sm: "min-h-9 gap-1.5 px-3 text-sm has-[>svg:first-child]:ps-2.5",
        lg: "min-h-12 gap-2.5 px-5 text-base has-[>svg:first-child]:ps-4.5",
        icon: "size-10",
        "icon-xs": "size-7",
        "icon-sm": "size-9",
        "icon-lg": "size-12",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  }
)

function Button({
  className,
  variant = "default",
  size = "default",
  ...props
}: ButtonPrimitive.Props & VariantProps<typeof buttonVariants>) {
  return (
    <ButtonPrimitive
      data-slot="button"
      className={cn(buttonVariants({ variant, size, className }))}
      {...props}
    />
  )
}

export { Button, buttonVariants }
