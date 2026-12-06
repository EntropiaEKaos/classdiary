export const PLATFORM_SLUG = "edusync-platform";
export const PLATFORM_SLUGS = [PLATFORM_SLUG, "classdiary-platform"] as const;

export function isPlatformOrganizationSlug(slug: string): boolean {
  return PLATFORM_SLUGS.some((candidate) => candidate === slug);
}

export function nonPlatformSlugFilter(): { notIn: string[] } {
  return { notIn: [...PLATFORM_SLUGS] };
}
