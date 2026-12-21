/**
 * Sidebar open/collapsed cookie. Plain module (no "use client") so the server layout
 * reads the same name the client shell writes; a constant exported from a client
 * module reaches a server component as a reference, not as its value.
 */
export const SIDEBAR_STATE_COOKIE = "sidebar_state";

/** Cookie value -> desktop sidebar open state; missing / unknown = open. */
export function parseSidebarState(value: string | undefined): boolean {
  return value !== "false";
}
