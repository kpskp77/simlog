# The backend is a compile-time choice, so every recipe reconfigures and runs both.
_default: sc-all sv-all

# SystemC: xmake test (category 1). SVDPI: xmake test (example + categories 2-4 in VCS).
# --with-sv=y installs the SV package with the sv-devel addon (no simulator required).
# --examples=y / --tests=y load development-only targets (never needed by package install).
# SVDPI examples/tests require --with-sv=y and VCS (selected inside examples/ and tests/).
test-sc:
  xmake f --backend=systemc --tests=y && xmake test

test-sv:
  xmake f --backend=svdpi --with-sv=y --tests=y && xmake test

# Same documented example output per backend.
example-sc:
  xmake f --backend=systemc --examples=y && xmake run example

example-sv:
  xmake f --backend=svdpi --with-sv=y --examples=y && xmake run example

sc-all: test-sc example-sc

sv-all: test-sv example-sv
