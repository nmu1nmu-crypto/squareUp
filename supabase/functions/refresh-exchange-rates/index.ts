// Fetches today's exchange rates from Frankfurter (https://frankfurter.dev,
// free, no API key, central-bank sources) and stores them in
// public.exchange_rates as "units per US dollar".
//
// Run once a day (see supabase/README.md for the schedule). Uses the
// service-role key that Supabase injects into Edge Functions, so it can write
// a table that app users can only read.

import { createClient } from "jsr:@supabase/supabase-js@2";

const SOURCE = "https://api.frankfurter.dev/v2/rates?base=USD";

type Row = { date: string; base: string; quote: string; rate: number };

Deno.serve(async (req) => {
  // Only the scheduler may trigger a refresh.
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return new Response("Forbidden", { status: 403 });
  }

  const res = await fetch(SOURCE, { headers: { accept: "application/json" } });
  if (!res.ok) {
    return new Response(`Rate source returned ${res.status}`, { status: 502 });
  }
  const body = await res.json();

  // v2 returns one row per currency; accept the older {date, rates} shape too.
  const rows: Row[] = Array.isArray(body)
    ? body
    : Object.entries(body.rates ?? {}).map(([quote, rate]) => ({
      date: body.date,
      base: body.base ?? "USD",
      quote,
      rate: rate as number,
    }));

  const records = rows
    .filter((r) =>
      /^[A-Z]{3}$/.test(r.quote) && typeof r.rate === "number" && r.rate > 0
    )
    .map((r) => ({
      currency: r.quote,
      per_usd: r.rate,
      rate_date: r.date,
      updated_at: new Date().toISOString(),
    }));

  if (records.length < 10) {
    return new Response("Too few rates returned; keeping yesterday's", {
      status: 502,
    });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const { error } = await supabase
    .from("exchange_rates")
    .upsert(records, { onConflict: "currency" });
  if (error) return new Response(error.message, { status: 500 });

  return Response.json({ updated: records.length, date: records[0].rate_date });
});
