#!/bin/bash
#-------------------------------------------------------------------------------
    #
    #  Filename       : regr.sh
    #  Author         : Huang Leilei
    #  Status         : draft
    #  Created        : 2022-01-25
    #  Description    : run regression
    #
#-------------------------------------------------------------------------------

#*** SUB FUNCTION **************************************************************
    # logPrm
    logPrm() {
        echo "***********************************************************************************"
        echo "*"
        echo "*   EDA_TYP     (type (vendor) of eda                      ) = $EDA_TYP    "
        echo "*   SIM_TOP     (name of the testbench                     ) = $SIM_TOP    "
        echo "*   COV_ENA     (collect coverage or not                   ) = $COV_ENA    "
        echo "*   COV_TOP     (name of the module to be collected        ) = $COV_TOP    "
        echo "*   T_V_DIR     (directory of test vectors                 ) = $T_V_DIR    "
        echo "*   T_V_PTN     (name/pattern of the targeted test vectors ) = $T_V_PTN    "
        echo "*   DBG_ENA     (debug or not                              ) = $DBG_ENA    "
        echo "*   STP_LVL     (stop all/cur case when encounter any error) = $STP_LVL    "
        echo "*   SED_DAT     (value of seed                             ) = $SED_DAT    "
        echo "*   DMP_WAV     (dump shm                                  ) = $DMP_WAV    "
        echo "*   DMP_WAV_BGN (begin time to dump shm                    ) = $DMP_WAV_BGN"
        echo "*   DMP_WAV_LVL (dump level of shm                         ) = $DMP_WAV_LVL"
        echo "*   DSP_PRM     (display parameters                        ) = $DSP_PRM    "
        echo "*   BAK_SIM     (backup simulation results                 ) = $BAK_SIM    "
        echo "*   JOB_NUM     (number of parallel running job            ) = $JOB_NUM    "
        echo "*"
        echo "***********************************************************************************"
    }

    # usrSkp
    usrSkp() {
        # do nothing
        SKIP="None"
    }


#*** MAIN BODY *****************************************************************
#--- PREV ------------------------------
    # note down start time
    timeRegrBgn=$(date +%s)

    # arguement
    {
        EDA_TYP=$1
        SIM_TOP=$2
        COV_ENA=$3
        COV_TOP=$4
        T_V_DIR=$5
        T_V_PTN=$6
        DBG_ENA=$7
        STP_LVL=$8
        SED_DAT=$9
        DMP_WAV=${10}
        DMP_WAV_BGN=${11}
        DMP_WAV_LVL=${12}
        DSP_PRM=${13}
        BAK_SIM=${14}
        JOB_NUM=${15}

        logPrm
    }

    # parameter
    LOG_SIMUL="simul_data/sim.log"
    LOG_ERROR="error.log"
    LOG_SKIPP="skip.log"
    DIR_CHECK="check_data"
    DIR_SIMUL="simul_data"
    DIR_SIMUL_REGR="simul_data_regr"
    MRK_ERROR="ERROR"

    # make directory
    mkdir -p $DIR_CHECK
    mkdir -p $DIR_SIMUL
    mkdir -p $DIR_SIMUL_REGR
    dirTb=$(basename `pwd`)
    for idx in $(seq 0 $((JOB_NUM - 1)))
    do
        rm -rf ../${dirTb}_${idx}
        cp -r . ../${dirTb}_${idx}
    done

    # find all test cases
    if [ "$T_V_PTN" == "none" ]
    then
        listTv=$(ls -v -d $T_V_DIR/*)
        numCase=$(ls -v -l $T_V_DIR/*/dut_setting.vh        | wc -l)
    else
        listTv=$(ls -v -d $T_V_DIR/$T_V_PTN)
        numCase=$(ls -v -l $T_V_DIR/$T_V_PTN/dut_setting.vh | wc -l)
    fi

    # reset counter
    numRun=0
    numSkp=0
    numErr=0
    idxRun=0


#--- CORE ------------------------------
    # main loop
    for dirTv in $listTv
    do
        # if it is a directory
        if [ -d $dirTv ]
        then
            # note down start time
            timeTvBgn=$(date +%s)

            # log info of the current test case
            echo "discovered test case: [$dirTv]"

            # update current number
            numRun=$((numRun + 1))

            # change directory
            cd ../${dirTb}_${idxRun}

            # note down short_name
            nameTv=${dirTv#$T_V_DIR\/}
            nameTv=${nameTv/\//_}
            ListNameTv[$idxRun]=$nameTv

            # link dv files
            echo "  linking dv files ..."
            rm -rf $DIR_CHECK/*
            listFile=$(ls -d $dirTv/*)
            for eachFile in $listFile
            do
                ln -f    $eachFile $DIR_CHECK/${eachFile##*/}
                #ln -f -s $eachFile $DIR_CHECK/${eachFile##*/}
            done

            # usrSkp
            usrSkp

            # run
            if [ "$SKIP" != "None" ]
            then
                # update skip number
                numSkp=$((numSkp + 1))

                # log skip info
                echo "  this case is skipped (skip reason: $SKIP)!"
                echo "$dirTv is skipped (skip reason: $SKIP)!" >> ../${dirTb}/$LOG_SKIPP
            else
                # !!! a recompilation could be forced by touch dut_setting.vh,
                # !!! but one has to have the authority to do so.
                # !!! as a result, i directly use "make clean" here.
                #touch $DIR_CHECK/dut_setting.vh
                make clean > /dev/null

                # run simulation
                echo "  running simulation... (enter q after press ctrl+c to exit)"
                if [ $COV_ENA == "on" ]
                then
                    make cov                        \
                        EDA_TYP=$EDA_TYP            \
                        COV_TOP=$COV_TOP            \
                        DBG_ENA=$DBG_ENA            \
                        STP_LVL=$STP_LVL            \
                        SED_DAT=$SED_DAT            \
                        DMP_WAV=$DMP_WAV            \
                        DMP_WAV_BGN=$DMP_WAV_BGN    \
                        DMP_WAV_LVL=$DMP_WAV_LVL    \
                    > /dev/null &
                else
                    make sim                        \
                        EDA_TYP=$EDA_TYP            \
                        DBG_ENA=$DBG_ENA            \
                        STP_LVL=$STP_LVL            \
                        SED_DAT=$SED_DAT            \
                        DMP_WAV=$DMP_WAV            \
                        DMP_WAV_BGN=$DMP_WAV_BGN    \
                        DMP_WAV_LVL=$DMP_WAV_LVL    \
                    > /dev/null &
                fi
            fi

            # block when parallel number reaches JOB_NUM-1 or current number reaches total case number
            if [ $idxRun -eq $((JOB_NUM - 1)) ] || [ $numRun -eq $numCase ]
            then
                # update run time
                while [ $(jobs | wc -l) -ne 0 ]
                do
                    timeEnd=$(date +%s)
                    printf "  delta time: %d min %d s; run time: %d min %d s (R/S/E/A=%d/%d/%d/%d)    \r"    \
                        $(((timeEnd-timeTvBgn  ) / 60                         ))                             \
                        $(((timeEnd-timeTvBgn  ) - (timeEnd-timeTvBgn  )/60*60))                             \
                        $(((timeEnd-timeRegrBgn) / 60                         ))                             \
                        $(((timeEnd-timeRegrBgn) - (timeEnd-timeRegrBgn)/60*60))                             \
                        $numRun                                                                              \
                        $numSkp                                                                              \
                        $numErr                                                                              \
                        $numCase
                    jobs > /dev/null    # I don't know why, but this line must be added
                    sleep 1
                done
                printf "                                                                            \r"

                # check result
                for idx in $(seq 0 $idxRun)
                do
                    # change direcory
                    cd ../${dirTb}_${idx}
                    nameTv=${ListNameTv[$idx]}

                    # early terminate (fatal)
                    if [ $(cat $LOG_SIMUL | grep '*E' | wc -l) -gt 0 ]
                    then
                        cat $LOG_SIMUL | grep '*E'
                        exit
                    fi

                    # update error number
                    if [ $(cat $LOG_SIMUL | grep $MRK_ERROR | wc -l) -gt 0 ]
                    then
                        numErr=$((numErr + 1))
                    fi

                    # log error info if exists
                    cat $LOG_SIMUL                      \
                        | sed -n "/$MRK_ERROR/p"        \
                        | sed -n "s/^/$nameTv -> /p"    \
                        | tee -a ../$dirTb/$LOG_ERROR

                    # save simulation results
                    if [ $BAK_SIM == "on" ]
                    then
                        echo "  saving simulation results..."
                        mv $DIR_SIMUL ../$dirTb/$DIR_SIMUL_REGR/$DIR_SIMUL_${nameTv}
                        cp $SIM_TOP.v ../$dirTb/$DIR_SIMUL_REGR/$DIR_SIMUL_${nameTv}
                        mkdir -p $DIR_SIMUL
                    fi
                done

                # note down run time
                timeEnd=$(date +%s)
                printf "  delta time: %d min %d s; run time: %d min %d s (R/S/E/A=%d/%d/%d/%d)    \n"    \
                    $(((timeEnd-timeTvBgn  ) / 60                         ))                             \
                    $(((timeEnd-timeTvBgn  ) - (timeEnd-timeTvBgn  )/60*60))                             \
                    $(((timeEnd-timeRegrBgn) / 60                         ))                             \
                    $(((timeEnd-timeRegrBgn) - (timeEnd-timeRegrBgn)/60*60))                             \
                    $numRun                                                                              \
                    $numSkp                                                                              \
                    $numErr                                                                              \
                    $numCase
                echo

                # early terminate (error)
                if [ $STP_LVL == "global" ]
                then
                    if [ $numErr -gt 0 ]
                        then
                        break
                    fi
                fi
            fi

            # update parallel counter
            if [ "$SKIP" == "None" ]
            then
                idxRun=$(((idxRun + 1) % JOB_NUM))
            fi
        fi
    done


#--- POST ------------------------------
    # display info
    {
        timeEnd=$(date +%s)

        logPrm

        echo "*"
        echo "*   REGRESSION FINISHED AT $(date)"
        if [ $numErr -gt 0 ]
        then
            echo "*                                                                                  "
            echo "*                                                         *********                "
            echo "*                                                      **           **             "
            echo "*         *                   *                      *               **            "
            echo "*          *                 *                     *                   *           "
            echo "*           *               *                     *                  ** *          "
            echo "*            *             *                     *         ***      *  * *         "
            echo "*             *           *                      *        *   *     *  * *         "
            echo "*              *         *                       *        *   *     *  *  *        "
            echo "*               *       *                        *        *   *      **   *        "
            echo "*                *     *                         *         ***            * ***    "
            echo "*                 *   *                           *                       *    *   "
            echo "*                  * *                            *     ***      *****     *   *   "
            echo "*                   *                             *    *   *    *    *     * **    "
            echo "*                  * *                            *   *    *     ****      **      "
            echo "*                 *   *                          *         *               *       "
            echo "*                *     *                        **       **                *       "
            echo "*               *       *                     **        *                  *       "
            echo "*              *         *                   *                             *       "
            echo "*             *           *                   *                            *       "
            echo "*            *             *                **                             *       "
            echo "*           *               *              *                               *       "
            echo "*          *                 *             *   **                          *       "
            echo "*         *                   *             ***  *                ***  **          "
            echo "*                                                *   * **    *    H L L            "
            echo "*                                                ***    ****   ***                 "
            echo "*                                                                                  "
        else
            echo "*                                                                                                            "
            echo "*                                                        ..***.....    .*.***..*.                            "
            echo "*                                                     .**.        *   *.          ..                         "
            echo "*                                   *               .*.           * .*              ..                       "
            echo "*                                  *               *.      *.     ***                 ..                     "
            echo "*                                 *                *       *  ..  **                   .*                    "
            echo "*                                *                 .*      *  ** .*           .*.......***.                  "
            echo "*                               *                    *     .. .  *.        .*.   .....    .                  "
            echo "*                              *              .*....***.   .* .          .**.**...   ..*.                    "
            echo "*                             *            .*.        ..*   * ..       .**..            .*                   "
            echo "*                            *            **             .  .* .  .                       *.                 "
            echo "*                           *            *.                  ...  .*    .       ..**.....  ..                "
            echo "*                          *           *                    *...***..    ..   .*.        **.*.               "
            echo "*                         *           *           .......        .....     .**          .*  **               "
            echo "*                        *           *        .**....**.           ...       ..        .*    *.              "
            echo "*       *               *            *      .*.    .*.              .         *       **..***.               "
            echo "*        *             *             *    ..      .*        .                 *      ***.                    "
            echo "*         *           *              *  .*.     ..         *                  *                              "
            echo "*          *         *               ..*.      ..        ... *                ..                             "
            echo "*           *       *                 .       ..      ..       **.            *          ..***HLL****.       "
            echo "*            *     *                         .*    .*.         ..**         *.      ..****..         .*.     "
            echo "*             *   *                          *   .*.           * *. *.      *    .*****.                     "
            echo "*              * *                           .  .*.            . .    ..   *   *..**.                        "
            echo "*               *                            *.*               ...      .***.*..*.                           "
            echo "*                                            *.               . *       **. *.                               "
            echo "*                                                            . *      *. .*                                  "
            echo "*                                                                                                            "
        fi
        echo "*     run time:        $(((timeEnd-timeRegrBgn) / 60)) min $(((timeEnd-timeRegrBgn) - (timeEnd-timeRegrBgn)/60*60)) s"
        echo "*     run/skp/err/all: $numRun / >>> $numSkp <<< / >>> $numErr <<< / $numCase"
        echo "*"
        echo "***********************************************************************************"
    }

    # remove run directories
    if [ $JOB_NUM -ne 1 ]
    then
        for idx in $(seq 0 $((JOB_NUM - 1)))
        do
            rm -rf ../${dirTb}_${idx}
        done
    fi
