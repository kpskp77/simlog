# The backend is a compile-time choice, so every recipe reconfigures and runs both.
_default: sc-all sv-all

# SystemC: xmake test (category 1). SVDPI: xmake test (categories 2-4 in VCS).
# The SVDPI backend always installs the SV package and requires the sv-devel addon
# (no simulator required by package install).
# --examples=y / --tests=y load development-only targets (never needed by package install).
# SVDPI examples/tests additionally require VCS (selected inside examples/ and tests/).
test-sc:
  xmake f --backend=systemc --tests=y && xmake test

test-sv:
  xmake f --backend=svdpi --tests=y && xmake test

# Same documented example output per backend.
example-sc:
  xmake f --backend=systemc --examples=y && xmake run example

example-sv:
  xmake f --backend=svdpi --examples=y && xmake run example

sc-all: test-sc example-sc

sv-all: test-sv example-sv
