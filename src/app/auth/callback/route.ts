import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

export async function GET(request: NextRequest) {
  const { searchParams, origin } = request.nextUrl;
  const code = searchParams.get("code");
  const nextParam = searchParams.get("next") ?? "/";
  const next = nextParam.startsWith("/") && !nextParam.startsWith("//") ? nextParam : "/";

  if (code) {
    const supabase = await createClient();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) return NextResponse.redirect(new URL(next, origin));
    // Lenken ble bestilt fra appen (eller en annen nettleser), så denne nettleseren mangler
    // PKCE-nøkkelen. Supabase har likevel bekreftet e-postadressen før den sendte oss hit.
    if (error.name === "AuthPKCECodeVerifierMissingError" || /code verifier/i.test(error.message)) {
      const target = new URL("/konto/bekreftet", origin);
      if (next === "/konto/nytt-passord") target.searchParams.set("passord", "1");
      return NextResponse.redirect(target);
    }
  }

  return NextResponse.redirect(new URL("/login?error=callback", origin));
}
