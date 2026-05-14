import http from "node:http";
import { SQSClient, SendMessageCommand } from "@aws-sdk/client-sqs";

const endpoint = process.env.AWS_ENDPOINT_URL ?? "http://localstack:4566";
const region = process.env.AWS_REGION ?? "us-east-1";
const port = Number(process.env.PORT ?? 8080);
const queueUrl = process.env.QUEUE_URL;

if (!queueUrl) {
  console.error("QUEUE_URL is required");
  process.exit(1);
}

const sqs = new SQSClient({ endpoint, region });

const server = http.createServer((req, res) => {
  if (req.method === "GET" && req.url === "/healthz") {
    res.writeHead(200).end("ok");
    return;
  }
  if (req.method !== "POST" || req.url !== "/jobs") {
    res.writeHead(404).end();
    return;
  }
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", async () => {
    try {
      const { MessageId } = await sqs.send(
        new SendMessageCommand({ QueueUrl: queueUrl, MessageBody: body || "{}" }),
      );
      console.log(`[node] queued ${MessageId}`);
      res.writeHead(202, { "content-type": "application/json" });
      res.end(JSON.stringify({ messageId: MessageId }));
    } catch (e) {
      console.error("[node] sqs:", e.message);
      res.writeHead(502).end(e.message);
    }
  });
});

server.listen(port, () => console.log(`[node] listening on :${port} -> ${queueUrl}`));
