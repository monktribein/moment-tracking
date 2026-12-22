/** Issue categories of a complaint (the same list as the server's complaint-state.ts). */
export const COMPLAINT_CATEGORIES: Record<string, string> = {
  inverter_not_working: "Inverter not working",
  inverter_error_code: "Error code on the display",
  inverter_power_or_charging: "Power output or charging issue",
  battery_not_charging: "Battery not charging",
  battery_low_backup: "Low backup",
  battery_discharge_or_not_working: "Battery discharging or not working",
  other_inverter_battery: "Other inverter or battery issue",
};

/** The issues that apply to an inverter or a battery. */
export const categoriesFor = (product: string) => Object.entries(COMPLAINT_CATEGORIES).filter(([k]) => k === "other_inverter_battery" || k.startsWith(`${product}_`));
