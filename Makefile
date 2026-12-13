SCRIPTS := build-image.sh install.sh tools/*.sh tests/run.sh \
           payload/opt/jetson-llm/lib.sh payload/opt/jetson-llm/setup.sh \
           payload/opt/jetson-llm/run-server.sh payload/opt/jetson-llm/jetson-llm

.PHONY: help lint test list

help:
	@echo "make lint   - shellcheck every script"
	@echo "make test   - run the test suite (needs sudo for the loop mount)"
	@echo "make list   - show the model presets"

lint:
	shellcheck -x -P payload/opt/jetson-llm $(SCRIPTS)

test:
	sudo tests/run.sh

list:
	@./build-image.sh --list
