import { expect, test } from "@playwright/test";
import { isPlatformOrganizationSlug, nonPlatformSlugFilter, PLATFORM_SLUG } from "../src/lib/platform-organization";

test("both platform aliases stay excluded from school tenants", () => {
  expect(PLATFORM_SLUG).toBe("edusync-platform");
  expect(isPlatformOrganizationSlug("classdiary-platform")).toBe(true);
  expect(isPlatformOrganizationSlug("edusync-platform")).toBe(true);
  expect(isPlatformOrganizationSlug("escola-real")).toBe(false);
  expect(nonPlatformSlugFilter()).toEqual({ notIn: ["edusync-platform", "classdiary-platform"] });
});
