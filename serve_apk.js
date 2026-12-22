const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = 3000;

const apks = {
  employee: {
    filename: 'EcoSor-Employee.apk',
    path: path.join(__dirname, 'EcoSor-Employee.apk'),
    title: 'Eco Sor Employee App',
    badge: 'RELEASE BUILD',
    badgeColor: '#10b981',
    description: 'Field executive, orders, distributor visits, attendance & punch-in app.',
    routes: ['/employee', '/EcoSor-Employee.apk', '/download/employee']
  },
  customer: {
    filename: 'EcoSor-Customer.apk',
    path: path.join(__dirname, 'EcoSor-Customer.apk'),
    title: 'Eco Sor Customer App',
    badge: 'RELEASE BUILD',
    badgeColor: '#3b82f6',
    description: 'Customer product registration, service requests & complaint tracking app.',
    routes: ['/customer', '/EcoSor-Customer.apk', '/download/customer']
  },
  tracking: {
    filename: 'MovementTracking.apk',
    path: path.join(__dirname, 'MovementTracking.apk'),
    title: 'Movement Tracking App',
    badge: 'PRODUCTION READY',
    badgeColor: '#f59e0b',
    description: 'Super Admin console & real-time field executive movement tracking app.',
    routes: ['/tracking', '/MovementTracking.apk', '/download', '/download/tracking']
  }
};

function formatSize(bytes) {
  return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
}

http.createServer((req, res) => {
  const url = req.url.split('?')[0];

  // Check if requesting an APK file
  for (const key of Object.keys(apks)) {
    const item = apks[key];
    if (item.routes.includes(url)) {
      if (!fs.existsSync(item.path)) {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        return res.end('APK file not found: ' + item.filename);
      }
      const stat = fs.statSync(item.path);
      res.writeHead(200, {
        'Content-Type': 'application/vnd.android.package-archive',
        'Content-Length': stat.size,
        'Content-Disposition': `attachment; filename="${item.filename}"`
      });
      return fs.createReadStream(item.path).pipe(res);
    }
  }

  // Otherwise show the download dashboard
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  
  const cardsHtml = Object.keys(apks).map(key => {
    const item = apks[key];
    const exists = fs.existsSync(item.path);
    const size = exists ? formatSize(fs.statSync(item.path).size) : 'Not found';
    const downloadRoute = item.routes[0];
    
    return `
      <div class="card">
        <div class="badge" style="background: ${item.badgeColor}22; color: ${item.badgeColor}; border: 1px solid ${item.badgeColor}44;">
          ● ${item.badge}
        </div>
        <h2>${item.title}</h2>
        <p class="desc">${item.description}</p>
        <div class="meta">
          <span>📦 <b>${item.filename}</b></span>
          <span>⚡ <b>${size}</b></span>
        </div>
        <a class="btn" href="${downloadRoute}">
          ⬇️ Download APK (${size})
        </a>
      </div>
    `;
  }).join('');

  res.end(`
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Eco Sor & Movement Tracking Apps - Download Center</title>
      <style>
        * { box-sizing: border-box; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
          margin: 0;
          padding: 30px 16px;
          background: #090d16;
          color: #f1f5f9;
          min-height: 100vh;
          display: flex;
          flex-direction: column;
          align-items: center;
        }
        .header {
          text-align: center;
          margin-bottom: 32px;
          max-width: 640px;
        }
        .header h1 {
          font-size: 28px;
          margin: 0 0 10px 0;
          background: linear-gradient(135deg, #38bdf8 0%, #818cf8 100%);
          -webkit-background-clip: text;
          -webkit-text-fill-color: transparent;
        }
        .header p {
          color: #94a3b8;
          font-size: 15px;
          margin: 0;
        }
        .grid {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
          gap: 24px;
          width: 100%;
          max-width: 1050px;
        }
        .card {
          background: #131c2e;
          border: 1px solid #1e293b;
          border-radius: 18px;
          padding: 24px;
          display: flex;
          flex-direction: column;
          transition: transform 0.2s, border-color 0.2s;
          box-shadow: 0 10px 25px rgba(0,0,0,0.3);
        }
        .card:hover {
          transform: translateY(-4px);
          border-color: #38bdf8;
        }
        .badge {
          display: inline-block;
          align-self: flex-start;
          padding: 4px 10px;
          border-radius: 20px;
          font-size: 11px;
          font-weight: 700;
          letter-spacing: 0.5px;
          margin-bottom: 14px;
        }
        .card h2 {
          font-size: 20px;
          margin: 0 0 8px 0;
          color: #ffffff;
        }
        .desc {
          font-size: 13px;
          color: #94a3b8;
          line-height: 1.5;
          margin: 0 0 18px 0;
          flex-grow: 1;
        }
        .meta {
          background: #0b1120;
          border-radius: 10px;
          padding: 10px 14px;
          font-size: 12px;
          color: #cbd5e1;
          display: flex;
          justify-content: space-between;
          margin-bottom: 16px;
        }
        .btn {
          display: block;
          text-align: center;
          background: linear-gradient(135deg, #2563eb, #1d4ed8);
          color: #ffffff;
          padding: 14px 20px;
          border-radius: 12px;
          font-weight: 700;
          font-size: 15px;
          text-decoration: none;
          box-shadow: 0 4px 14px rgba(37,99,235,0.4);
          transition: all 0.2s;
        }
        .btn:hover {
          background: linear-gradient(135deg, #1d4ed8, #1e40af);
          box-shadow: 0 6px 20px rgba(37,99,235,0.6);
        }
        .footer {
          margin-top: 40px;
          text-align: center;
          font-size: 12px;
          color: #64748b;
        }
      </style>
    </head>
    <body>
      <div class="header">
        <h1>APK Download Portal</h1>
        <p>Latest Production & Release APKs for Mobile & Field Staff</p>
      </div>

      <div class="grid">
        ${cardsHtml}
      </div>

      <div class="footer">
        Moment Tracking & Eco Sor Release • Connected to Live Backend
      </div>
    </body>
    </html>
  `);
}).listen(PORT, '0.0.0.0', () => {
  console.log('HTTP Server listening on port ' + PORT);
});
