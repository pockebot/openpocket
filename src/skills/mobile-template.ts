import type { LoadedSkill } from "./skill-loader.js";

export const MOBILE_SCHEMA = "openpocket.mobile/v1";

export interface MobileTemplate {
  schema: typeof MOBILE_SCHEMA;
  name: string;
  instruction: string;
}

function textField(value: unknown, max: number): string {
  if (typeof value !== "string" || !value.trim() || value.trim().length > max
      || /[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value)) {
    throw new Error("Mobile templates require single-line text (name: 1–40, instruction: 1–240 UTF-16 units).");
  }
  return value.trim();
}

/** Never serialize a desktop script, its environment, credentials, or an approval. */
export function mobileTemplate(name: unknown, instruction: unknown): MobileTemplate {
  return { schema: MOBILE_SCHEMA, name: textField(name, 40), instruction: textField(instruction, 240) };
}

export function templateFromSkill(skill: Pick<LoadedSkill, "name" | "metadata">): MobileTemplate {
  const mobile = skill.metadata?.mobile;
  if (!mobile || typeof mobile !== "object" || Array.isArray(mobile)
      || Object.keys(mobile).length !== 1 || !Object.hasOwn(mobile, "instruction")) {
    throw new Error("This skill must opt in via metadata.mobile with exactly one field: instruction.");
  }
  return mobileTemplate(skill.name, (mobile as Record<string, unknown>).instruction);
}
