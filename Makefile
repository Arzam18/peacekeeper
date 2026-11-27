EXE = peacekeeper-dev
EVALFILE = src/default.nn
SOURCES := src/*.cpp

CXX ?= g++
CXXFLAGS := -pthread -std=c++17 -O3 -ffast-math -DNDEBUG \
	-DVERSION=-1 -DNETWORK_FILE=\"$(EVALFILE)\"
LINKER :=
SUFFIX :=

ifeq ($(OS),Windows_NT)
	SUFFIX := .exe
else
	LINKER := -lm
endif

ifeq ($(ANDROID),1)
	# The Android workflow uses the NDK API-24 compiler and baseline NEON.
	CXXFLAGS += -march=armv8-a+simd -fno-strict-aliasing
else
	# Keep the original desktop performance/link behavior.
	CXXFLAGS += -march=native -static
	ifeq ($(OS),Windows_NT)
		CXXFLAGS += -Wl,--stack,33554432
	endif
endif

OUT := $(EXE)$(SUFFIX)

$(EXE): $(SOURCES)
	$(CXX) $^ $(CXXFLAGS) -o $(OUT) $(LINKER)

clean:
	rm -f $(OUT)
