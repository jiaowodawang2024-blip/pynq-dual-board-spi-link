.EXPORT_ALL_VARIABLES:
SHELL          := /bin/bash

PRJ_DIR        := ../../

EDA_TYP        := syn

DUT_TOP        := spi_link_tx_top
DUT_INC        := $(PRJ_DIR)/src/spi_link_cpu_managed_arq/spi_link_cpu_managed_arq_inc.f
DUT_LIB        := $(PRJ_DIR)/src/spi_link_cpu_managed_arq/spi_link_cpu_managed_arq_lib.f
DUT_SRC        := $(PRJ_DIR)/src/spi_link_cpu_managed_arq/spi_link_cpu_managed_arq_rtl.f

SIM_TOP        ?= tb_spi_link_arq_cpu_managed
SIM_LST        := sim_spi_link_cpu_managed_arq.f

COV_TOP        ?= $(DUT_TOP)

T_V_DIR        ?= check_data
T_V_PTN        ?= none

DBG_ENA        ?= on

STP_LVL        ?= local

SED_DAT        ?= 0

DMP_WAV        ?= off
DMP_WAV_BGN    ?= 0
DMP_WAV_LVL    ?= ASTF

DSP_PRM        ?= off

BAK_SIM        ?= off

JOB_NUM        ?= 1

include ../script/makefile.mk
