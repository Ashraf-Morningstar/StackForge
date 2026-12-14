import express, { Request, Response } from "express";
import cors from "cors";
import swaggerJsdoc from "swagger-jsdoc";
import swaggerUi from "swagger-ui-express";

const app = express();
const PORT = process.env.PORT || 5000;

app.use(cors());
app.use(express.json());

const swaggerSpec = swaggerJsdoc({
  definition: {
    openapi: "3.0.0",
    info: {
      title: "Full-Stack Express + TypeScript API",
      version: "1.0.0",
      description: "Starter API with Swagger docs, TypeScript, and Express",
    },
  },
  apis: ["./src/**/*.ts"],
});

app.use("/api-docs", swaggerUi.serve, swaggerUi.setup(swaggerSpec));

/**
 * @openapi
 * /api/health:
 *   get:
 *     summary: Health check endpoint
 *     responses:
 *       200:
 *         description: OK
 */
app.get("/api/health", (_req: Request, res: Response) => {
  res.json({ status: "ok", stack: ["Node.js", "Express", "TypeScript", "Swagger"] });
});

app.get("/api/lessons", (_req: Request, res: Response) => {
  res.json([
    { id: 1, topic: "HTML/CSS & Tailwind", level: "Beginner" },
    { id: 2, topic: "JavaScript & TypeScript", level: "Core" },
    { id: 3, topic: "Node.js + Express + Next.js", level: "Full-Stack" },
  ]);
});

if (require.main === module) {
  app.listen(PORT, () => {
    console.log(`Express API running on http://localhost:${PORT}`);
    console.log(`Swagger Docs at http://localhost:${PORT}/api-docs`);
  });
}

export default app;
