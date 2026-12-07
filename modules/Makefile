SUBDIRS = snapman messages config basext streams allram checkpoint

.PHONY: subdirs $(SUBDIRS)

.PHONY: clean

subdirs: $(SUBDIRS)

$(SUBDIRS):
	$(MAKE) -C $@

clean:
	for dir in $(SUBDIRS); do \
		$(MAKE) -C $$dir clean; \
	done

