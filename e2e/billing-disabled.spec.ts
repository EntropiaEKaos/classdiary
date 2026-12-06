import { expect, test } from "@playwright/test";
import { createSaasCheckout } from "../src/lib/saas-checkout";
import { reconcileBillingSubscription } from "../src/lib/billing-reconciliation";
import { isBootstrapDisabled } from "../src/lib/production-mode";

test("disabled production rejects online payment before data access", async () => {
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
    expect(isBootstrapDisabled()).toBe(true);
  } finally {
    for (const key of ["BILLING_PROVIDER", "ADMIN_BOOTSTRAP_DISABLED", "ADMIN_BOOTSTRAP_TOKEN"]) {
      if (before[key] === undefined) delete process.env[key];
      else process.env[key] = before[key];
    }
  }
});

test("unconfigured webhook and bootstrap endpoints reject HTTP requests", async ({ request }) => {
  test.skip(!process.env.E2E_BASE_URL, "requires isolated application HTTP server");
  expect((await request.post("/api/billing/webhook", { data: {} })).status()).toBe(503);
  expect((await request.post("/api/bootstrap", { data: {} })).status()).toBe(503);
});
