.PHONY: build test verify package benchmark multilingual-smoke charts

build:
	swift build

test:
	swift test

verify:
	./scripts/verify.sh

package:
	./scripts/package.sh

benchmark:
	./scripts/run-public-benchmark.sh

multilingual-smoke:
	./scripts/run-multilingual-smoke.sh

charts: snapshot
	./benchmarks/scripts/generate-charts.py \
		--summary benchmarks/results/a1-151-pipeline-summary.json \
		--baselines benchmarks/competitor-baselines.json \
		--presentation benchmarks/config/presentation.json \
		--multilingual benchmarks/results/a1-multilingual-synthetic-smoke.json \
		--output assets/benchmarks

.PHONY: snapshot check-benchmarks
snapshot:
	python3 benchmarks/scripts/readme_snapshot.py

check-benchmarks:
	python3 benchmarks/scripts/check-publication.py
	python3 benchmarks/scripts/readme_snapshot.py --check
	python3 -B -m unittest discover -s benchmarks/scripts -p 'test_delivery_report.py'
