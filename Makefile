# Makefile for grammar-card
# Usage:
#   make test      run the ERT tests (no network needed)
#   make compile   byte-compile and treat warnings as errors
#   make checkdoc  check the documentation strings
#   make live      send one real request to LanguageTool
#   make clean     remove compiled files

EMACS ?= emacs
BATCH  = $(EMACS) -Q --batch -L .

.PHONY: all test compile checkdoc live clean

all: compile checkdoc test

test:
	$(BATCH) -L test -l ert -l test/grammar-card-test.el \
	  -f ert-run-tests-batch-and-exit

compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile grammar-card.el

checkdoc:
	$(BATCH) --eval '(checkdoc-file "grammar-card.el")'

live:
	$(BATCH) -l test/live-check.el

clean:
	rm -f *.elc test/*.elc
