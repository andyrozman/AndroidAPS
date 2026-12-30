package app.aaps.pump.common.driver

import app.aaps.core.data.pump.defs.PumpType


/**
 * This class is to be used by older pump drivers, so that they become compatible with pump-common V2
 */
class PumpDriverDummyConfiguration : PumpDriverConfiguration {

    override fun getPumpType(): PumpType {
        return PumpType.GENERIC_AAPS
    }

    override var logPrefix: String = "Dummy"

    override var canHandleDST: Boolean = false

    override var hasService: Boolean = false

}