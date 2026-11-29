<?php

namespace App\Domain\SmartList;

use RuntimeException;

/** The language model could not be reached or returned something unusable. */
class InterpretationFailed extends RuntimeException {}
