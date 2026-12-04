const express = require('express');
const client = require('prom-client');

const app = express();
const PORT = process.env.PORT || 3000;
const VERSION = process.env.APP_VERSION || 'v1';

// ---------- Prometheus metrics (used by the monitoring server) ----------
client.collectDefaultMetrics();
const httpRequests = new client.Counter({
  name: 'http_requests_total',
  help: 'Total HTTP requests',
  labelNames: ['path']
});

app.use((req, res, next) => {
  httpRequests.inc({ path: req.path });
  next();
});

// ---------- Pages ----------
app.get('/', (req, res) => {
  res.send(`<h1>Welcome to ShopEasy - deployed by CI/CD!</h1>
<p>Version: ${VERSION}</p>
<p><a href="/products">Products</a> | <a href="/billing">Billing</a></p>`);
});

app.get('/products', (req, res) => {
  res.send('<h1>Products</h1><p>Shoes, Bags, Watches</p>');
});

app.get('/billing', (req, res) => {
  res.send('<h1>Billing</h1><p>Your cart total is Rs. 0</p>');
});

// ---------- Health check (used by Kubernetes and the Lambda function) ----------
app.get('/health', (req, res) => {
  res.json({ status: 'UP', version: VERSION });
});

// ---------- Metrics endpoint (scraped by Prometheus) ----------
app.get('/metrics', async (req, res) => {
  res.set('Content-Type', client.register.contentType);
  res.end(await client.register.metrics());
});

app.listen(PORT, () => console.log(`ShopEasy ${VERSION} running on port ${PORT}`));
