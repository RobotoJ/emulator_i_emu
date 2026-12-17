#!/bin/make
export	PREFIX	:=	
export	CC	:=	$(PREFIX)gcc
export	LD	:=	$(CC)
export	OBJCOPY	:=	$(PREFIX)objcopy
export	NM	:=	$(PREFIX)nm
export	SIZE	:=	$(PREFIX)size

#SANITIZE	:=	-fsanitize=address
SANITIZE	:=

#-------------------------------------------------------------------------------
.SUFFIXES:
#-------------------------------------------------------------------------------
TARGET		:=	emulator
INCLUDES	:=	include
SOURCES		:=	src
BUILD		:=	build
MAC_APP		:=	$(BUILD)/Emulator I.app

OPTFLAGS	:=	-O3 -flto

CFLAGS		:=	$(OPTFLAGS) -g -Wall -std=c99 \
			-ffunction-sections -fdata-sections \
			$(INCLUDE) -DUNIX $(SANITIZE) \
			-DUSE_FLOAT

ifeq ($(shell uname -s),Darwin)
    LDFLAGS := -Wl,-x -Wl,-dead_strip $(SANITIZE) $(OPTFLAGS) -lm
    MAPFLAGS := -Wl,-map,$(@:.elf=.map)
else
    LDFLAGS := -Wl,-x -Wl,--gc-sections $(SANITIZE) $(OPTFLAGS) -lm
    MAPFLAGS := -Wl,-Map=$(@:.elf=.map)
endif

CFILES		:=	$(foreach dir,$(SOURCES),$(notdir $(wildcard $(dir)/*.c)))

ifneq ($(BUILD),$(notdir $(CURDIR)))
#-------------------------------------------------------------------------------
export	DEPSDIR	:=	$(CURDIR)/$(BUILD)
export	OFILES	:=	$(CFILES:.c=.o)
export	VPATH	:=	$(foreach dir,$(SOURCES),$(CURDIR)/$(dir)) $(CURDIR)
export	INCLUDE	:=	$(foreach dir,$(INCLUDES),-I$(CURDIR)/$(dir)) \
				-I$(CURDIR)/$(BUILD)
export	OUTPUT	:=	$(CURDIR)/$(TARGET)

.PHONY: $(BUILD) clean all macos-app

$(BUILD):
	@echo compiling...
	@[ -d $@ ] || mkdir -p $@
	@$(MAKE) --no-print-directory -C $(BUILD) -f $(CURDIR)/Makefile

clean:
	@echo "[CLEAN]"
	@rm -rf $(BUILD) $(TFILES) $(OFILES) demo

macos-app:
	@echo "[MACOS APP]"
	@mkdir -p "$(BUILD)/Emulator I.app/Contents/MacOS" "$(BUILD)/Emulator I.app/Contents/Resources"
	@clang -O3 -g -Wall -std=c99 -DUNIX -DUSE_FLOAT -Iinclude \
		src/emulator.c src/z80.c src/z80info.c src/trace.c macos/main.m \
		-framework Cocoa -framework AudioToolbox -lm -o "$(BUILD)/Emulator I.app/Contents/MacOS/Emulator I"
	@cp macos/Info.plist "$(BUILD)/Emulator I.app/Contents/Info.plist"
	@cp roms/820816-0181.bin "$(BUILD)/Emulator I.app/Contents/Resources/820816-0181.bin"

$(TARGET): $(TFILES)

else

#-------------------------------------------------------------------------------
# main target
#-------------------------------------------------------------------------------
.PHONY: all

all: $(OUTPUT)

$(OUTPUT): $(TARGET).elf
	@cp $(TARGET).elf $(OUTPUT)

%.o: %.c
	@echo "[CC]    $(notdir $@)"
	@$(CC) -MMD -MP -MF $(DEPSDIR)/$*.d $(CFLAGS) -c $< -o $@
	@#$(CC) -S $(CFLAGS) -o $(@:.o=.s) $< # create assembly file

$(TARGET).elf: $(OFILES)
	@echo "[LD]    $(notdir $@)"
	@$(LD) $(LDFLAGS) $(OFILES) -o $@ $(MAPFLAGS)

-include $(DEPSDIR)/*.d

#-------------------------------------------------------------------------------
endif
#-------------------------------------------------------------------------------
