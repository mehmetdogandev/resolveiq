import { redirect } from "next/navigation";

/** The customer panel moved out of the support app into its own portal. */
export default function CustomerPortalRedirect() {
  redirect("/portal");
}
