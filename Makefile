.PHONY: build test verify package benchmark charts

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

charts:
	./benchmarks/scripts/generate-charts.py \
		--summary benchmarks/results/a1-151-pipeline-summary.json \
		--baselines benchmarks/competitor-baselines.json \
		--presentation benchmarks/config/presentation.json \
		--output assets/benchmarks
