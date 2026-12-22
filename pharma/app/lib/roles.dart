/// Roles of a pharma company that use this app. Admins use the web dashboard.
const pharmaRoles = {'mr', 'asm', 'rsm', 'zsm', 'nsm', 'hr'};

const roleNames = {
  'mr': 'Medical Representative',
  'asm': 'Area Sales Manager',
  'rsm': 'Regional Sales Manager',
  'zsm': 'Zonal Sales Manager',
  'nsm': 'National Sales Manager',
  'hr': 'HR',
};

/// The pharma modules the platform owner can sell (see backend company-modules.ts).
class PharmaModule {
  PharmaModule._();
  static const doctors = 'pharma_doctors';
  static const trade = 'pharma_trade';
  static const products = 'pharma_products';
  static const visits = 'pharma_visits';
  static const dcr = 'pharma_dcr';
  static const tourPlans = 'pharma_tour_plans';
  static const hr = 'hr';
}

/// Work types of a DCR or a tour plan day (same list as the API).
const workTypes = ['field', 'meeting', 'training', 'admin', 'transit', 'leave', 'holiday', 'other'];
