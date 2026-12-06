import { expect, test } from "@playwright/test";
import { createSaasCheckout } from "../src/lib/saas-checkout";
import { reconcileBillingSubscription } from "../src/lib/billing-reconciliation";
import { POST as webhook } from "../src/app/api/billing/webhook/route";
import { POST as bootstrap } from "../src/app/api/bootstrap/route";

test("disabled production rejects external payment and bootstrap before data access", async () => {
  const before = { ...process.env };
  try {
    process.env.BILLING_PROVIDER = "disabled";
    process.env.ADMIN_BOOTSTRAP_DISABLED = "true";
    process.env.ADMIN_BOOTSTRAP_TOKEN = "test-only-token-never-used-in-production";
    await expect(createSaasCheckout({
      organizationId: "not-a-real-organization",
      requestedByUserId: "not-a-real-user",
      plan: "STARTER",
      seats: 1,
      returnUrl: "https://example.invalid",
      idempotencyKey: "test-disabled-billing",
    })).rejects.toThrow("Cobranças online temporariamente desativadas");
    await expect(reconcileBillingSubscription("not-a-real-organization"))
      .rejects.toThrow("Cobranças online temporariamente desativadas");
    expect((await webhook(new Request("https://example.invalid/api/billing/webhook", {
      method: "POST", body: "{}",
    }))).status).toBe(503);
    expect((await bootstrap(new Request("https://example.invalid/api/bootstrap", {
      method: "POST", body: "{}",
    }))).status).toBe(503);
  } finally {
    for (const key of ["BILLING_PROVIDER", "ADMIN_BOOTSTRAP_DISABLED", "ADMIN_BOOTSTRAP_TOKEN"]) {
      if (before[key] === undefined) delete process.env[key];
      else process.env[key] = before[key];
    }
  }
});
