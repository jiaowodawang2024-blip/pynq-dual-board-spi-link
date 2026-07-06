#-------------------------------------------------------------------------------
    #
    #  Filename       : makefile
    #  Author         : Huang Leilei
    #  Status         : draft
    #  Created        : 2022-01-25
    #  Description    : run compilation, check and simulation
    #
#-------------------------------------------------------------------------------
    #  Modified       : 2025-08-30 by XBB
    #  Description    : add -debug_acc; no need to specify the PLI (novas_args)
    #  Modified       : 2025-10-15 by XBB
    #  Description    : EDA_OPT_SIM add +fsdb+functions 
#-------------------------------------------------------------------------------

#*** PARAMETEr *****************************************************************
SHELL = /bin/bash

# EDA_CMD
ifeq ($(EDA_TYP), cds)
    EDA_CMD = ncverilog         \
              $(EDA_OPT_SIM)    \
              $(EDA_OPT_DEF)    \
              $(EDA_OPT_LST)    \
              $(EDA_OPT_LOG)
else
    EDA_CMD = rm -f        synopsys_sim.setup      ;\
              cp ../script/synopsys_sim.setup  .    ;\
              vcs                                   \
              -debug_access+all                     \
              -R                                    \
              $(EDA_OPT_DEF)                        \
              $(EDA_OPT_LST)                        \
              $(EDA_OPT_SIM)                        \
              $(EDA_OPT_LOG)                        
endif

# EDA_OPT_SIM
ifeq ($(EDA_TYP), cds)
    EDA_OPT_SIM = +access+r             \
                  -ALLOWREDEFINITION    \
#                  +nospecify            \
#                  +ncseq_udp_delay+1    \
                  +nctop+$(SIM_TOP)
else
    EDA_OPT_SIM = -full64              \
                  -top $(SIM_TOP)     \
                  -error=noMPD         \
				  +fsdb+functions      \
#                  ${novas_args}              \
                  +sdfverbose              \
                  +mindelays             \
                  +overlap              \
                  -negdelay              \
                  +neg_tchk              
#                  +maxdelays              \
#                  -negdelay              \
#                  +neg_tchk
#                  -sdf min:counter_flow_test:"./postdata/counter_flow_test.CBESTN40.f_m40_1p32_V3.0.sdf" \
#                  +neg_tchk \
#                  -negdelay
#                  +nospecify        
endif

# EDA_OPT_DEF
ifeq ($(EDA_TYP), cds)
    EDA_OPT_DEF = $(EDA_OPT_DEF_TMP)                         \
                  +define+SHM_KNOB=\"$(DMP_WAV)\"            \
                  +define+SHM_TIME_BGN=$(DMP_WAV_BGN)        \
                  +define+SHM_ENUM_LVL=\"$(DMP_WAV_LVL)\"
else
    EDA_OPT_DEF = $(EDA_OPT_DEF_TMP)                      \
                  +define+FSDB_KNOB=\"$(DMP_WAV)\"        \
                  +define+FSDB_TIME_BGN=$(DMP_WAV_BGN)
endif
EDA_OPT_DEF_TMP = +define+SIM_TOP=$(SIM_TOP)             \
                  +define+SIM_CSTR_TOP=\"$(SIM_TOP)\"    \
                  +define+DUT_TOP=$(DUT_TOP)             \
                  +define+DUT_CSTR_TOP=\"$(DUT_TOP)\"    \
                  +define+KNOB_DBUG=\"$(DBG_ENA)\"       \
                  +define+ENUM_STOP=\"$(STP_LVL)\"       \
                  +define+DATA_SEED=$(SED_DAT)          

# EDA_OPT_LST
EDA_OPT_LST = -f tmp_inc.f    \
              -f tmp_lft.f

# EDA_OPT_LOG
EDA_OPT_LOG = -l simul_data/sim.log


#*** USAGE *********************************************************************
default:
	@ clear
	@ echo "MAKE TARGETS:                                                                                                                     "
	@ echo "  Single Targets                                                                                                                  "
	@ echo "    com_view                                                                         elaborate designs with ncverilog             "
	@ echo "                                                                                     show the elaboration warnings and errors     "
	@ echo "    chk_view                                                                         elaborate designs with verdi                 "
	@ echo "                                                                                     show the elaboration warnings and errors     "
	@ echo "    sim              [EDA_TYP=<vendor>]                                              simulate designs with ncverilog              "
	@ echo "                     [DBG_ENA=<state>]                                                                                            "
	@ echo "                     [STP_LVL=<state>]                                                                                            "
	@ echo "                     [SED_DAT=<seed>]                                                                                             "
	@ echo "                     [DMP_WAV=<state>] [DMP_WAV_BGN=<time>] [DMP_WAV_LVL=<level>]                                                 "
	@ echo "    sim_view         [EDA_TYP=<vendor>]                                              show the waveform                            "
	@ echo "    cov              [COV_TOP=<module_name>]                                         do coverage collection with ncverilog        "
	@ echo "    cov_view                                                                         show the coverage reports                    "
	@ echo "    find                                                                             rebuild RTL and sim filelists from files     "
	@ echo "    clean                                                                            clean temperary files                        "
	@ echo "    cleanall                                                                         clean all generated files                    "
	@ echo "                                                                                                                                  "
	@ echo "  Regression Targets                                                                                                              "
	@ echo "    sim_regr         [EDA_TYP=<vendor>]                                              run regression for simulation                "
	@ echo "                     [T_V_DIR=<test_directory>] [T_V_PTN=<test_target>]                                                           "
	@ echo "                     [DBG_ENA=<state>]                                                                                            "
	@ echo "                     [STP_LVL=<state>]                                                                                            "
	@ echo "                     [SED_DAT=<seed>]                                                                                             "
	@ echo "                     [DMP_WAV=<state>] [DMP_WAV_BGN=<time>] [DMP_WAV_LVL=<level>]                                                 "
	@ echo "                     [DSP_PRM=<state>]                                                                                            "
	@ echo "                     [BAK_SIM=<state>]                                                                                            "
	@ echo "                     [JOB_NUM=<number>]                                                                                           "
	@ echo "    sim_regr_view    [EDA_TYP=<vendor>]                                              show the regression results for simulation   "
	@ echo "    cov_regr         [COV_TOP=<module_name>]                                         run regression for coverage                  "
	@ echo "                     [T_V_DIR=<test_directory>] [T_V_PTN=<test_target>]                                                           "
	@ echo "                     [DBG_ENA=<state>]                                                                                            "
	@ echo "                     [SED_DAT=<seed>]                                                                                             "
	@ echo "                     [JOB_NUM=<number>]                                                                                           "
	@ echo "    cov_regr_view                                                                    show the regression results for coverage     "
	@ echo "                                                                                                                                  "
	@ echo "  Parameters                                                                                                                      "
	@ echo "    EDA_TYP          syn / cds                                                       type (vendor) of eda (synopsys, cadence)     "
	@ echo "    COV_TOP                                                                          name of the module to do coverage collection "
	@ echo "    T_V_DIR                                                                          directory of the interested test vectors     "
	@ echo "    T_V_PTN                                                                          pattern of the interested test vectors       "
	@ echo "    DBG_ENA          on / off                                                        enable debug code                            "
	@ echo "    STP_LVL          global / local / off                                            stop all/cur/no case when encounter any error"
	@ echo "    SED_DAT          %d                                                              seed of random function                      "
	@ echo "    DMP_WAV          on / off                                                        dump shm                                     "
	@ echo "    DMP_WAV_BGN      %d                                                              begin time to dump shm                       "
	@ echo "    DMP_WAV_LVL      as (all) / a (just tb)                                          dump level of shm                            "
	@ echo "    DSP_PRM          on / off                                                        display parameters                           "
	@ echo "    BAK_SIM          on / off                                                        backup simulation results                    "
	@ echo "    JOB_NUM          %d                                                              number of jobs running parallelly            "
	@ echo "                                                                                                                                  "
	@ echo "NOTE:                                                                                                                             "
	@ echo "                                                                                                                                  "
	@ echo "  EDA_TYP=syn is not supported by com, com_view, cov, cov_view, cov_regr and cov_regr_view                                        "
	@ echo "                                                                                                                                  "


#*** MAIN BODY *****************************************************************
#--- SINGLE TASKS ----------------------
find:
	@ mkdir -p "$(dir $(DUT_SRC))"
	@ { \
	    echo "// Auto-generated by make find. Manual edits will be overwritten."; \
	    find "$(PRJ_DIR)/src" -type f \( -name "*.v" -o -name "*.sv" \) -printf "%P\n" \
	        | sort \
	        | sed 's#^#$$PRJ_DIR/src/#'; \
	  } > "$(DUT_SRC)"
	@ { \
	    echo "// Auto-generated by make find. Manual edits will be overwritten."; \
	    find . \( -type d \( -name "simul_data" -o -name "simul_data_regr" -o -name "csrc" -o -name "simv.daidir" -o -name "INCA_libs" -o -name "verdiLog" -o -name ".simvision" \) \) -prune \
	        -o -type f \( -name "*.v" -o -name "*.sv" \) -print \
	        | sort; \
	  } > "$(SIM_LST)"
	@ echo "Updated $(DUT_SRC)"
	@ echo "Updated $(SIM_LST)"

full2unique:
	@ echo "-f $(SIM_LST)" >  tmp.f
	@ echo "-f $(DUT_INC)" >> tmp.f
	@ echo "-f $(DUT_LIB)" >> tmp.f
	@ echo "-f $(DUT_SRC)" >> tmp.f
	@ chmod a+x ../script/full2unique.pl
	@ ../script/full2unique.pl tmp.f tmp_inc.f "INC"
	@ ../script/full2unique.pl tmp.f tmp_lft.f "LFT"

com_view: clean full2unique
	@  mkdir -p simul_data
	@- $(EDA_CMD) +elaborate
	@  echo '-----------------------------------'
	@  echo '- WARNINGS                        -'
	@  echo '-----------------------------------'
	@- cat simul_data/sim.log    \
	   | grep    '*W'            \
	   | grep -v 'MRSTAR'        \
	   | grep -v 'RECOME'
	@  echo '-----------------------------------'
	@  echo '- ERRORS                          -'
	@  echo '-----------------------------------'
	@- cat simul_data/sim.log    \
	   | grep    '*E'

chk_view: clean full2unique
	@  mkdir -p simul_data
	@  echo 'PLEASE WAIT FOR A LITTLE WHILE...'
	@  verdi -sx              \
	         -nogui           \
	         $(EDA_OPT_DEF)   \
	         $(EDA_OPT_LST) > /dev/null
	@  cp verdiLog/compiler.log simul_data/com.log
	@  echo '-----------------------------------'
	@  echo '- WARNINGS                        -'
	@  echo '-----------------------------------'
	@- cat simul_data/com.log              \
	   | grep -v 'Unknown argument -sx'    \
	   | grep    '*Warning*' -A 1
	@  echo '-----------------------------------'
	@  echo '- ERRORS                          -'
	@  echo '-----------------------------------'
	@- cat simul_data/com.log        \
	   | grep -v 'redefined'         \
	   | grep    '*Error*'   -A 1    \

sim: full2unique
	@ mkdir -p simul_data
	@ $(EDA_CMD)

sim_view:
	@ if [ $(EDA_TYP) = cds ]                                 ;\
	  then                                                     \
	    simvision -64bit                                       \
	              -waves                                       \
	              simul_data/wave_form.shm/wave_form.trn &     \
	  else                                                     \
	    verdi                                               \
	          -ssf                                             \
	          $(EDA_OPT_DEF)                                   \
	          $(EDA_OPT_LST)                                   \
	          simul_data/wave_form.fsdb &                      \
	  fi

cov: full2unique
	@ $(EDA_CMD)                  \
	  +nccovdut+$(COV_TOP)        \
	  +nccoverage+all             \
	  +nccovworkdir+simul_data    \
	  -covoverwrite

cov_view:
	@ imc -gui -load simul_data/scope/test &

clean:
	@ rm -rf INCA_libs
	@ rm -rf tmp*.f
	@ rm -rf novas.*
	@ rm -rf verdiLog
	@ rm -rf .simvision
	@ rm -rf *.log*
	@ rm -rf *cov_work*
	@ rm -rf imc.*

cleanall:: clean
	@ rm -rf simul_data
	@ rm -rf simul_data_regr


#--- REGRESSION TASKS ------------------
sim_regr: cleanall
	@ clear
	@ chmod a+x ../script/regr.sh
	@ ../script/regr.sh $(EDA_TYP)        \
	                    $(SIM_TOP)        \
	                    off               \
	                    $(COV_TOP)        \
	                    "$(T_V_DIR)"      \
	                    "$(T_V_PTN)"      \
	                    $(DBG_ENA)        \
	                    $(STP_LVL)        \
	                    $(SED_DAT)        \
	                    $(DMP_WAV)        \
	                    $(DMP_WAV_BGN)    \
	                    $(DMP_WAV_LVL)    \
	                    $(DSP_PRM)        \
	                    $(BAK_SIM)        \
	                    $(JOB_NUM)        \
	                    | tee sim_regr.log

sim_regr_view:
	@ cat error.log

cov_regr: cleanall
	@ clear
	@ chmod a+x ../script/regr.sh
	@ ../script/regr.sh $(EDA_TYP)        \
	                    $(SIM_TOP)        \
	                    on                \
	                    $(COV_TOP)        \
	                    "$(T_V_DIR)"      \
	                    "$(T_V_PTN)"      \
	                    $(DBG_ENA)        \
	                    global            \
	                    $(SED_DAT)        \
	                    off               \
	                    $(DMP_WAV_BGN)    \
	                    $(DMP_WAV_LVL)    \
	                    $(DSP_PRM)        \
	                    on                \
	                    $(JOB_NUM)        \
	                    | tee cov_regr.log

cov_regr_view:
	@ rm -rf cov_work
	@ imc -execcmd "merge simul_data_regr*/*/*/*/* -out merge"
	@ imc -gui -load cov_work/scope/merge &
