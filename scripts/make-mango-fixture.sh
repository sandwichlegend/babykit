#!/bin/bash
# Zips the synthetic Mango CSV files into the fixture the Mango Import tests read.
# The data is made up. Never put a real Mango export in the repo.
set -euo pipefail
cd "$(dirname "$0")/../Tests/BabylogCoreTests/Fixtures"
rm -f mango-synthetic.zip
(cd mango-synthetic && zip -q -X -9 ../mango-synthetic.zip ./*.csv)
