type Environment = Record<string, string | undefined>;

export function isOnlineBillingDisabled(env: Environment = process.env): boolean {
  return env.BILLING_PROVIDER?.trim().toLowerCase() === "disabled";
}

export function isBootstrapDisabled(env: Environment = process.env): boolean {
  return env.ADMIN_BOOTSTRAP_DISABLED?.trim().toLowerCase() === "true";
}

export function assertOnlineBillingEnabled(env: Environment = process.env): void {
  if (isOnlineBillingDisabled(env)) {
    throw new Error("Cobranças online temporariamente desativadas.");
  }
}
