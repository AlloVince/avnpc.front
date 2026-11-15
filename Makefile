.PHONY: start stop restart status logs

start:
	@scripts/dev-runtime.sh start

stop:
	@scripts/dev-runtime.sh stop

restart:
	@scripts/dev-runtime.sh restart

status:
	@scripts/dev-runtime.sh status

logs:
	@scripts/dev-runtime.sh logs
