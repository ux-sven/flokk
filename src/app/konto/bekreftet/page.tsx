import type { Metadata } from "next";
import Link from "next/link";
import { AuthCard, FormSuccess } from "@/components/auth-card";

export const metadata: Metadata = { title: "E-post bekreftet" };

/**
 * Hit kommer bekreftelseslenker som ikke kan logge inn i denne nettleseren, typisk fordi kontoen
 * ble laget i iPhone-appen. Adressen er likevel bekreftet av Supabase.
 */
export default async function ConfirmedPage({ searchParams }: PageProps<"/konto/bekreftet">) {
  const { passord } = await searchParams;

  if (passord) {
    return (
      <AuthCard title="Nytt passord" subtitle="Lenken må åpnes der du ba om den.">
        <FormSuccess title="Ba du om nytt passord i appen?">
          Skriv inn koden fra e-posten i appen. Ba du om det på nett, åpne lenken i den samme nettleseren, eller be om
          en ny lenke.
        </FormSuccess>
        <p className="text-center text-sm text-muted-foreground">
          <Link href="/konto/glemt-passord" className="font-medium text-foreground hover:underline">
            Be om ny lenke
          </Link>
        </p>
      </AuthCard>
    );
  }

  return (
    <AuthCard title="E-postadressen er bekreftet" subtitle="Velkommen til flokken.">
      <FormSuccess title="Alt klart">
        Gå tilbake til Flokk-appen og logg inn med e-postadressen og passordet ditt.
      </FormSuccess>
      <p className="text-center text-sm text-muted-foreground">
        Bruker du Flokk på nett?{" "}
        <Link href="/login" className="font-medium text-foreground hover:underline">
          Logg inn her
        </Link>
      </p>
    </AuthCard>
  );
}
