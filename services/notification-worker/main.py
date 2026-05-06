import logging


def configure_logging() -> None:
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )


def main() -> int:
    configure_logging()
    logger = logging.getLogger("notification-worker")
    logger.info("worker starting")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())