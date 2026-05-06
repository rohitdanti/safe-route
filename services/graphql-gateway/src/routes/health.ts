import { Router, type Router as ExpressRouter } from "express";

const SERVICE_NAME = "graphql-gateway";

function buildStatusResponse() {
  return {
    status: "ok",
    service: SERVICE_NAME
  };
}

export function createHealthRouter(): ExpressRouter {
  const router = Router();

  router.get("/health", (_request, response) => {
    response.status(200).json(buildStatusResponse());
  });

  router.get("/ready", (_request, response) => {
    response.status(200).json(buildStatusResponse());
  });

  return router;
}