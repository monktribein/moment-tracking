#!/usr/bin/env node
/**
 * Gives one distributor a realistic set of orders, so the ES Distributor App has something to show.
 *
 *   ADMIN_EMAIL=you@company.com ADMIN_PASSWORD='...' node tools/seed_demo_orders.mjs 7300000207
 *
 * The argument is the distributor's mobile number. It signs in as the company's Super Admin (the
 * same login as the web dashboard) and uses the normal API, so every order gets its document
 * number, status history and audit entry exactly as if it had been entered by hand. Nothing is
 * written to the database directly, and nothing is sent to anyone: this script sends no messages
 * itself (the server may, if WhatsApp is switched on for the company).
 *
 * It creates 6 orders for that distributor, in the states a distributor really sees:
 *   processed (dispatched), approved, payment waiting to be checked, payment rejected,
 *   rejected by the company, and cancelled.
 * It refuses to run twice for the same distributor (use --force to add them anyway).
 *
 * API_URL defaults to https://moment-tracking.onrender.com/api . The server may be asleep: the first
 * request can take about a minute.
 */
const API = (process.env.API_URL || 'https://moment-tracking.onrender.com/api').replace(/\/$/, '');
const mobile = process.argv.find((a, i) => i >= 2 && /^\d{10}$/.test(a));
const force = process.argv.includes('--force');

if (!mobile || !process.env.ADMIN_EMAIL || !process.env.ADMIN_PASSWORD) {
  console.error("Usage: ADMIN_EMAIL=... ADMIN_PASSWORD='...' node tools/seed_demo_orders.mjs <distributor mobile, 10 digits> [--force]");
  process.exit(1);
}

// A real (1x1 pixel) PNG, standing in for the photo of the payment slip.
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });

let token = '';
async function call(method, path, body, form) {
  const headers = { Authorization: `Bearer ${token}` };
  if (body) headers['Content-Type'] = 'application/json';
  const res = await fetch(`${API}${path}`, { method, headers, body: form ?? (body ? JSON.stringify(body) : undefined), signal: AbortSignal.timeout(90_000) });
  const json = await res.json().catch(() => null);
  if (!res.ok) throw new Error(`${method} ${path}: ${res.status} ${JSON.stringify(json?.message ?? json)}`);
  return json?.data ?? json;
}

let step = 0;
const utr = () => `UTR${Date.now().toString().slice(-8)}${String(++step).padStart(3, '0')}`;

async function main() {
  console.log(`Signing in to ${API} ...`);
  const login = await fetch(`${API}/auth/login`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: process.env.ADMIN_EMAIL, password: process.env.ADMIN_PASSWORD }), signal: AbortSignal.timeout(90_000) });
  const session = await login.json().catch(() => null);
  if (!login.ok) throw new Error(`Sign-in failed: ${session?.message ?? login.status}`);
  token = session.data.token;
  if (session.data.admin?.role === 'platform_owner') throw new Error('Sign in as the company Super Admin, not the platform owner.');

  const found = await call('GET', `/v1/distributors?search=${mobile}&limit=20`);
  const distributor = (Array.isArray(found) ? found : []).find((d) => d.mobile === mobile);
  if (!distributor) throw new Error(`No distributor with mobile ${mobile} in this company.`);
  if (!distributor.isActive) throw new Error(`${distributor.firmName} is inactive. Activate it first.`);
  console.log(`Distributor: ${distributor.firmName} (${distributor.distributorCode})`);

  const existing = await call('GET', `/v1/purchase-requests?distributorId=${distributor.id}&limit=1`).catch(() => []);
  if (existing.length && !force) throw new Error(`${distributor.firmName} already has orders. Nothing was created (add --force to create these as well).`);

  const products = (await call('GET', '/v1/products?active=true&limit=100')).filter((p) => p.isActive !== false);
  if (products.length < 2) throw new Error('Add at least two products first (More > Orders & payments > Products).');
  const pick = (i) => products[i % products.length];
  const lines = (...pairs) => pairs.map(([i, quantity]) => ({ productId: pick(i).id, quantity }));

  const create = async (remarks, items) => (await call('POST', '/v1/purchase-requests', { distributorId: distributor.id, remarks, items }, undefined)).request;
  const pay = (order, amount, method) => {
    const form = new FormData();
    form.append('amount', String(amount));
    form.append('method', method);
    form.append('paymentDate', today);
    form.append('utr', utr());
    form.append('file', new Blob([PNG], { type: 'image/png' }), 'payment-slip.png');
    return call('POST', `/v1/purchase-requests/${order.id}/payment-proof`, undefined, form);
  };
  const submit = (order) => call('POST', `/v1/purchase-requests/${order.id}/submit`, {});
  const act = (order, action, body) => call('POST', `/v1/purchase-requests/${order.id}/${action}`, body ?? {});

  // 1. Sent: paid, checked, approved and handed over for invoicing.
  let o = await create('Festive season stock', lines([0, 10], [1, 20]));
  await pay(o, 186000, 'neft'); await submit(o);
  await act(o, 'verify-payment', { note: 'Matched with the bank statement' });
  await act(o, 'approve');
  await act(o, 'process', { externalInvoiceRef: `INV-${new Date().getFullYear()}-${String(Math.floor(Date.now() / 1000) % 10000).padStart(4, '0')}` });
  console.log('  1/6 dispatched order');

  // 2. Approved, waiting to be sent.
  o = await create('Monthly restock', lines([1, 8], [2, 4]));
  await pay(o, 98000, 'upi'); await submit(o);
  await act(o, 'verify-payment', { note: 'UPI received' });
  await act(o, 'approve');
  console.log('  2/6 approved order');

  // 3. Payment sent, the company has not checked it yet.
  o = await create('Battery scheme order', lines([1, 30]));
  await pay(o, 135000, 'rtgs'); await submit(o);
  console.log('  3/6 payment waiting to be checked');

  // 4. Payment bounced: the distributor has to pay again.
  o = await create('Solar hybrid trial', lines([0, 2]));
  await pay(o, 64000, 'upi'); await submit(o);
  await act(o, 'reject-payment', { reason: 'The amount does not match the bank record' });
  console.log('  4/6 payment rejected');

  // 5. Rejected by the company after the payment was accepted.
  o = await create('Budget inverters', lines([2, 15]));
  await pay(o, 72000, 'upi'); await submit(o);
  await act(o, 'verify-payment');
  await act(o, 'reject', { reason: 'Model out of stock this month. Please order another model instead.' });
  console.log('  5/6 rejected order');

  // 6. Placed twice by mistake.
  o = await create('Duplicate order', lines([2, 5]));
  await pay(o, 26000, 'upi'); await submit(o);
  await act(o, 'cancel', { reason: 'Placed twice by mistake' });
  console.log('  6/6 cancelled order');

  console.log(`\nDone. Sign in to the app as ${distributor.firmName}: the 6 orders are under Orders and Payments.`);
}

main().catch((e) => {
  console.error(`\nStopped: ${e.message}`);
  process.exit(1);
});
