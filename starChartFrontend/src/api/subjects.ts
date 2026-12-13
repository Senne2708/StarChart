import type { Subject } from "./protocol";

type SubjectInfo = {
  value: Subject;
  label: string;
  /** Shown before the name, e.g. on the Home page */
  icon: string;
  /** A Mantine colour. Yellow, red and teal are left out: they mean reward, take away and cash in. */
  color: string;
};

/** Every class, in display order. Matches `Subject` in the Rust protocol crate. */
export const SUBJECTS: SubjectInfo[] = [
  { value: "art", label: "Art", icon: "🎨", color: "pink" },
  { value: "ilp", label: "ILP", icon: "🧭", color: "grape" },
  { value: "maths", label: "Maths", icon: "➗", color: "blue" },
  { value: "english", label: "English", icon: "📖", color: "indigo" },
  { value: "science", label: "Science", icon: "🔬", color: "green" },
  { value: "humanities", label: "Humanities", icon: "🌍", color: "orange" },
  { value: "citizenship", label: "Citizenship", icon: "🤝", color: "cyan" },
  { value: "vocational", label: "Vocational", icon: "🛠️", color: "lime" },
  { value: "options", label: "Options", icon: "✨", color: "gray" },
];

function subjectInfo(subject: Subject): SubjectInfo | undefined {
  return SUBJECTS.find((s) => s.value === subject);
}

export function subjectLabel(subject: Subject): string {
  return subjectInfo(subject)?.label ?? subject;
}

export function subjectIcon(subject: Subject): string {
  return subjectInfo(subject)?.icon ?? "📘";
}

export function subjectColor(subject: Subject): string {
  return subjectInfo(subject)?.color ?? "blue";
}
