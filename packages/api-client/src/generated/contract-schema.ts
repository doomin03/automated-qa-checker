// Generated from server OpenAPI. Do not edit.
export const schemas = {
  "AdministrationStatus": {
    "properties": {
      "identityStorage": {
        "enum": [
          "provisioned",
          "managed"
        ],
        "type": "string"
      },
      "mutationSupported": {
        "type": "boolean"
      }
    },
    "required": [
      "identityStorage",
      "mutationSupported"
    ],
    "type": "object"
  },
  "AgentArtifactManifestDto": {
    "additionalProperties": false,
    "properties": {
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json"
        ],
        "type": "string"
      },
      "path": {
        "pattern": "^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,250}\\.(png|json)$",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "caseId",
      "path",
      "sha256",
      "size",
      "mimeType"
    ],
    "type": "object"
  },
  "AgentArtifactReceiptDto": {
    "additionalProperties": false,
    "properties": {
      "artifactId": {
        "format": "uuid",
        "type": "string"
      },
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json"
        ],
        "type": "string"
      },
      "path": {
        "pattern": "^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,250}\\.(png|json)$",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      },
      "uploaded": {
        "type": "boolean"
      }
    },
    "required": [
      "caseId",
      "path",
      "sha256",
      "size",
      "mimeType",
      "artifactId",
      "uploaded"
    ],
    "type": "object"
  },
  "AgentArtifactUploadRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "artifactId": {
        "format": "uuid",
        "type": "string"
      },
      "base64": {
        "format": "byte",
        "maxLength": 13981016,
        "type": "string"
      },
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json"
        ],
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "fence",
      "caseId",
      "artifactId",
      "sha256",
      "mimeType",
      "base64"
    ],
    "type": "object"
  },
  "AgentCapabilitySetDto": {
    "additionalProperties": false,
    "properties": {
      "actions": {
        "default": [],
        "items": {
          "description": "Canonical public Engine action name for the pinned release; server and local capability allowlists intersect. Aliases are forbidden.",
          "maxLength": 128,
          "minLength": 1,
          "type": "string"
        },
        "maxItems": 100,
        "type": "array"
      },
      "platforms": {
        "default": [],
        "items": {
          "enum": [
            "web",
            "android",
            "ios"
          ],
          "type": "string"
        },
        "maxItems": 3,
        "type": "array"
      }
    },
    "required": [
      "platforms",
      "actions"
    ],
    "type": "object"
  },
  "AgentCaseResultDto": {
    "additionalProperties": false,
    "properties": {
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "resultJson": {
        "description": "Opaque Engine JSON; exact public Engine schema, UTF-8 byte/depth limits and immutable snapshot validation apply.",
        "maxLength": 1048576,
        "minLength": 2,
        "type": "string"
      }
    },
    "required": [
      "caseId",
      "resultJson"
    ],
    "type": "object"
  },
  "AgentCaseSnapshotDto": {
    "additionalProperties": false,
    "properties": {
      "blueprintJson": {
        "description": "Opaque Engine JSON; exact public Engine schema, UTF-8 byte/depth limits and immutable snapshot validation apply.",
        "maxLength": 1048576,
        "minLength": 2,
        "type": "string"
      },
      "blueprintSnapshotHash": {
        "pattern": "^sha256:[a-f0-9]{64}$",
        "type": "string"
      },
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "publishedVersion": {
        "allOf": [
          {
            "$ref": "#/components/schemas/AgentCaseSnapshotPublishedVersionDto"
          }
        ],
        "nullable": true,
        "type": "object"
      },
      "resources": {
        "items": {
          "$ref": "#/components/schemas/AgentResourceManifestDto"
        },
        "maxItems": 128,
        "minItems": 0,
        "type": "array"
      }
    },
    "required": [
      "caseId",
      "blueprintJson",
      "blueprintSnapshotHash",
      "resources",
      "publishedVersion"
    ],
    "type": "object"
  },
  "AgentCaseSnapshotPublishedVersionDto": {
    "additionalProperties": false,
    "properties": {
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "versionId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      }
    },
    "required": [
      "versionId",
      "sha256"
    ],
    "type": "object"
  },
  "AgentClaimRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "capabilities": {
        "$ref": "#/components/schemas/AgentCapabilitySetDto"
      },
      "claimRequestId": {
        "format": "uuid",
        "type": "string"
      },
      "engineContractSha256": {
        "description": "SHA-256 of exact public Engine contracts/releases/qa-contract-<engineVersion>.json bytes; not the runtime file manifest or npm tarball hash.",
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "engineContractVersion": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "engineVersion": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "projectIds": {
        "items": {
          "maxLength": 128,
          "minLength": 1,
          "type": "string"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      },
      "protocolVersion": {
        "enum": [
          "0.1.0-draft.1"
        ],
        "type": "string"
      },
      "resourceKeys": {
        "items": {
          "maxLength": 256,
          "minLength": 1,
          "type": "string"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "claimRequestId",
      "protocolVersion",
      "engineVersion",
      "engineContractVersion",
      "capabilities",
      "resourceKeys",
      "projectIds",
      "engineContractSha256"
    ],
    "type": "object"
  },
  "AgentClaimResponseDto": {
    "additionalProperties": false,
    "properties": {
      "claimRequestId": {
        "format": "uuid",
        "type": "string"
      },
      "lease": {
        "$ref": "#/components/schemas/AgentLeaseDto"
      }
    },
    "required": [
      "claimRequestId",
      "lease"
    ],
    "type": "object"
  },
  "AgentCompleteRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "artifactManifest": {
        "items": {
          "$ref": "#/components/schemas/AgentArtifactManifestDto"
        },
        "maxItems": 256,
        "minItems": 0,
        "type": "array"
      },
      "caseResults": {
        "items": {
          "$ref": "#/components/schemas/AgentCaseResultDto"
        },
        "maxItems": 32,
        "minItems": 0,
        "type": "array"
      },
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "executionStatus": {
        "enum": [
          "finished",
          "blocked",
          "infra_error",
          "cancelled"
        ],
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "reason": {
        "maxLength": 4096,
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "fence",
      "caseResults",
      "executionStatus",
      "reason",
      "cleanupState",
      "artifactManifest"
    ],
    "type": "object"
  },
  "AgentCompleteResponseDto": {
    "additionalProperties": false,
    "properties": {
      "accepted": {
        "type": "boolean"
      },
      "acceptedThrough": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "artifacts": {
        "items": {
          "$ref": "#/components/schemas/AgentArtifactReceiptDto"
        },
        "maxItems": 256,
        "minItems": 0,
        "type": "array"
      },
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "completionReceipt": {
        "format": "uuid",
        "nullable": true,
        "type": "string"
      },
      "deliveryClosed": {
        "type": "boolean"
      },
      "evidenceStatus": {
        "enum": [
          "pending",
          "missing",
          "verified"
        ],
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      },
      "quarantined": {
        "type": "boolean"
      }
    },
    "required": [
      "leaseId",
      "fence",
      "accepted",
      "acceptedThrough",
      "completionReceipt",
      "deliveryClosed",
      "evidenceStatus",
      "cleanupState",
      "quarantined",
      "artifacts"
    ],
    "type": "object"
  },
  "AgentDeliveryDto": {
    "additionalProperties": false,
    "properties": {
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "deliverySequence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "engineEventJson": {
        "description": "Opaque Engine JSON; exact public Engine schema, UTF-8 byte/depth limits and immutable snapshot validation apply.",
        "maxLength": 1048576,
        "minLength": 2,
        "type": "string"
      }
    },
    "required": [
      "deliverySequence",
      "caseId",
      "engineEventJson"
    ],
    "type": "object"
  },
  "AgentEventsRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "events": {
        "items": {
          "$ref": "#/components/schemas/AgentDeliveryDto"
        },
        "maxItems": 100,
        "minItems": 1,
        "type": "array"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "fence",
      "events"
    ],
    "type": "object"
  },
  "AgentEventsResponseDto": {
    "additionalProperties": false,
    "properties": {
      "acceptedThrough": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "leaseId",
      "fence",
      "acceptedThrough"
    ],
    "type": "object"
  },
  "AgentExecutionPolicyDto": {
    "additionalProperties": false,
    "properties": {
      "allowedOrigins": {
        "default": [],
        "items": {
          "description": "Exact normalized http(s) origin. Empty denies all web navigation.",
          "maxLength": 2048,
          "minLength": 1,
          "type": "string"
        },
        "maxItems": 100,
        "type": "array"
      },
      "allowProduction": {
        "default": false,
        "description": "Production execution requires BOTH this server policy and explicit local opt-in. Missing means deny.",
        "type": "boolean"
      },
      "nativeApps": {
        "default": [],
        "items": {
          "$ref": "#/components/schemas/AgentExecutionPolicyNativeAppsItemDto"
        },
        "maxItems": 100,
        "type": "array"
      },
      "platform": {
        "enum": [
          "web",
          "android",
          "ios"
        ],
        "type": "string"
      },
      "resourceKey": {
        "description": "Must equal Lease.resourceKey; resolves only through registered local physical device/browser slot mapping.",
        "maxLength": 256,
        "minLength": 1,
        "type": "string"
      },
      "secretRefs": {
        "default": [],
        "items": {
          "maxLength": 128,
          "minLength": 1,
          "pattern": "^[A-Za-z][A-Za-z0-9_.-]{0,127}$",
          "type": "string"
        },
        "maxItems": 100,
        "type": "array"
      }
    },
    "required": [
      "resourceKey",
      "platform",
      "allowedOrigins",
      "nativeApps",
      "secretRefs",
      "allowProduction"
    ],
    "type": "object"
  },
  "AgentExecutionPolicyNativeAppsItemDto": {
    "additionalProperties": false,
    "properties": {
      "activities": {
        "default": [],
        "items": {
          "maxLength": 256,
          "minLength": 1,
          "type": "string"
        },
        "maxItems": 100,
        "type": "array"
      },
      "appId": {
        "maxLength": 256,
        "minLength": 1,
        "type": "string"
      },
      "platform": {
        "enum": [
          "android",
          "ios"
        ],
        "type": "string"
      }
    },
    "required": [
      "platform",
      "appId",
      "activities"
    ],
    "type": "object"
  },
  "AgentHeartbeatRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "lastAcknowledgedSequence": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "fence",
      "lastAcknowledgedSequence",
      "cleanupState"
    ],
    "type": "object"
  },
  "AgentHeartbeatResponseDto": {
    "additionalProperties": false,
    "properties": {
      "acceptedThrough": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "cancelRequested": {
        "type": "boolean"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      },
      "state": {
        "enum": [
          "active",
          "reporting",
          "expired",
          "quarantined"
        ],
        "type": "string"
      },
      "validForMs": {
        "maximum": 30000,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "leaseId",
      "fence",
      "validForMs",
      "cancelRequested",
      "state",
      "acceptedThrough"
    ],
    "type": "object"
  },
  "AgentHistoricalArtifactDto": {
    "additionalProperties": false,
    "properties": {
      "base64": {
        "format": "byte",
        "maxLength": 13981016,
        "type": "string"
      },
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json"
        ],
        "type": "string"
      },
      "path": {
        "pattern": "^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,250}\\.(png|json)$",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "caseId",
      "path",
      "sha256",
      "size",
      "mimeType",
      "base64"
    ],
    "type": "object"
  },
  "AgentHistoricalEvidenceRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "artifact": {
        "$ref": "#/components/schemas/AgentHistoricalArtifactDto"
      },
      "caseResults": {
        "items": {
          "$ref": "#/components/schemas/AgentCaseResultDto"
        },
        "maxItems": 32,
        "minItems": 0,
        "type": "array"
      },
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "events": {
        "items": {
          "$ref": "#/components/schemas/AgentDeliveryDto"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      },
      "evidenceRequestId": {
        "format": "uuid",
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "ownerInstanceId": {
        "format": "uuid",
        "type": "string"
      },
      "reportingInstanceId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "agentId",
      "reportingInstanceId",
      "ownerInstanceId",
      "fence",
      "evidenceRequestId",
      "events",
      "caseResults",
      "cleanupState"
    ],
    "type": "object"
  },
  "AgentHistoricalEvidenceResponseDto": {
    "additionalProperties": false,
    "properties": {
      "disposition": {
        "enum": [
          "historical_quarantine"
        ],
        "type": "string"
      },
      "executionPermission": {
        "enum": [
          false
        ],
        "type": "boolean"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      },
      "receiptId": {
        "format": "uuid",
        "type": "string"
      },
      "recorded": {
        "type": "boolean"
      },
      "resourceReleased": {
        "enum": [
          false
        ],
        "type": "boolean"
      }
    },
    "required": [
      "receiptId",
      "leaseId",
      "recorded",
      "executionPermission",
      "resourceReleased",
      "disposition"
    ],
    "type": "object"
  },
  "AgentInstanceReleaseRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "ownerInstanceId": {
        "format": "uuid",
        "type": "string"
      },
      "ownerStopped": {
        "enum": [
          true
        ],
        "type": "boolean"
      },
      "receipts": {
        "items": {
          "$ref": "#/components/schemas/AgentInstanceReleaseRequestReceiptsItemDto"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      },
      "reportingInstanceId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "reportingInstanceId",
      "ownerInstanceId",
      "ownerStopped",
      "agentId",
      "receipts"
    ],
    "type": "object"
  },
  "AgentInstanceReleaseRequestReceiptsItemDto": {
    "additionalProperties": false,
    "properties": {
      "acceptedThrough": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "completionReceipt": {
        "format": "uuid",
        "type": "string"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "leaseId",
      "completionReceipt",
      "acceptedThrough"
    ],
    "type": "object"
  },
  "AgentInstanceReleaseResponseDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "ownerInstanceId": {
        "format": "uuid",
        "type": "string"
      },
      "released": {
        "description": "False acknowledges this bounded receipt batch but keeps the owner; true only when all owned leases are independently releasable.",
        "type": "boolean"
      },
      "remainingReceipts": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "reportingInstanceId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "reportingInstanceId",
      "ownerInstanceId",
      "agentId",
      "released",
      "remainingReceipts"
    ],
    "type": "object"
  },
  "AgentKnownLeaseDto": {
    "additionalProperties": false,
    "properties": {
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "lastAcknowledgedSequence": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      },
      "ownerInstanceId": {
        "format": "uuid",
        "type": "string"
      },
      "terminalResultHashes": {
        "items": {
          "$ref": "#/components/schemas/AgentKnownLeaseTerminalResultHashesItemDto"
        },
        "maxItems": 32,
        "minItems": 0,
        "type": "array"
      }
    },
    "required": [
      "leaseId",
      "fence",
      "ownerInstanceId",
      "lastAcknowledgedSequence",
      "cleanupState",
      "terminalResultHashes"
    ],
    "type": "object"
  },
  "AgentKnownLeaseTerminalResultHashesItemDto": {
    "additionalProperties": false,
    "properties": {
      "caseId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      }
    },
    "required": [
      "caseId",
      "sha256"
    ],
    "type": "object"
  },
  "AgentLeaseDto": {
    "additionalProperties": false,
    "properties": {
      "acceptedThrough": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "cancelRequested": {
        "type": "boolean"
      },
      "cases": {
        "items": {
          "$ref": "#/components/schemas/AgentCaseSnapshotDto"
        },
        "maxItems": 32,
        "minItems": 1,
        "type": "array"
      },
      "engineContractSha256": {
        "description": "SHA-256 of exact public Engine contracts/releases/qa-contract-<engineVersion>.json bytes; not the runtime file manifest or npm tarball hash.",
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "engineContractVersion": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "engineVersion": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "executionId": {
        "format": "uuid",
        "type": "string"
      },
      "executionPolicy": {
        "$ref": "#/components/schemas/AgentExecutionPolicyDto"
      },
      "fence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "heartbeatIntervalMs": {
        "enum": [
          5000
        ],
        "type": "integer"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "jobAttempt": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      },
      "leaseId": {
        "format": "uuid",
        "type": "string"
      },
      "projectId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "protocolVersion": {
        "enum": [
          "0.1.0-draft.1"
        ],
        "type": "string"
      },
      "requestTimeoutMs": {
        "enum": [
          5000
        ],
        "type": "integer"
      },
      "resourceKey": {
        "maxLength": 256,
        "minLength": 1,
        "type": "string"
      },
      "safetyMarginMs": {
        "enum": [
          5000
        ],
        "type": "integer"
      },
      "state": {
        "enum": [
          "active",
          "reporting",
          "closed",
          "expired",
          "quarantined",
          "recovered"
        ],
        "type": "string"
      },
      "suitePolicy": {
        "$ref": "#/components/schemas/AgentSuitePolicyDto"
      },
      "validForMs": {
        "maximum": 30000,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "leaseId",
      "executionId",
      "projectId",
      "jobAttempt",
      "fence",
      "resourceKey",
      "cases",
      "engineVersion",
      "engineContractVersion",
      "protocolVersion",
      "state",
      "validForMs",
      "heartbeatIntervalMs",
      "requestTimeoutMs",
      "safetyMarginMs",
      "cancelRequested",
      "acceptedThrough",
      "engineContractSha256",
      "executionPolicy",
      "suitePolicy"
    ],
    "type": "object"
  },
  "AgentOperatorRecoveryDto": {
    "additionalProperties": false,
    "properties": {
      "confirmedAt": {
        "format": "date-time",
        "type": "string"
      },
      "id": {
        "format": "uuid",
        "type": "string"
      },
      "newFence": {
        "maximum": 9007199254740991,
        "minimum": 2,
        "type": "integer"
      },
      "priorFence": {
        "maximum": 9007199254740991,
        "minimum": 1,
        "type": "integer"
      }
    },
    "required": [
      "id",
      "confirmedAt",
      "priorFence",
      "newFence"
    ],
    "type": "object"
  },
  "AgentReconcileDecisionDto": {
    "additionalProperties": false,
    "properties": {
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "type": "string"
      },
      "completionReceipt": {
        "format": "uuid",
        "nullable": true,
        "type": "string"
      },
      "deliveryClosed": {
        "type": "boolean"
      },
      "directive": {
        "enum": [
          "resume",
          "cancel",
          "quarantine",
          "observe"
        ],
        "type": "string"
      },
      "evidenceStatus": {
        "enum": [
          "pending",
          "missing",
          "verified"
        ],
        "type": "string"
      },
      "lease": {
        "$ref": "#/components/schemas/AgentLeaseDto"
      },
      "operatorRecovery": {
        "allOf": [
          {
            "$ref": "#/components/schemas/AgentOperatorRecoveryDto"
          }
        ],
        "nullable": true,
        "type": "object"
      },
      "reason": {
        "maxLength": 4096,
        "minLength": 1,
        "type": "string"
      }
    },
    "required": [
      "operatorRecovery",
      "completionReceipt",
      "deliveryClosed",
      "evidenceStatus",
      "lease",
      "directive",
      "reason",
      "cleanupState"
    ],
    "type": "object"
  },
  "AgentReconcileRequestDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "knownLeases": {
        "items": {
          "$ref": "#/components/schemas/AgentKnownLeaseDto"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "knownLeases"
    ],
    "type": "object"
  },
  "AgentReconcileResponseDto": {
    "additionalProperties": false,
    "properties": {
      "agentId": {
        "maxLength": 128,
        "minLength": 1,
        "type": "string"
      },
      "decisions": {
        "items": {
          "$ref": "#/components/schemas/AgentReconcileDecisionDto"
        },
        "maxItems": 100,
        "minItems": 0,
        "type": "array"
      },
      "hasMore": {
        "type": "boolean"
      },
      "instanceId": {
        "format": "uuid",
        "type": "string"
      },
      "instanceState": {
        "enum": [
          "active",
          "observer",
          "quarantined",
          "released"
        ],
        "type": "string"
      },
      "nextCursor": {
        "maxLength": 512,
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "agentId",
      "instanceId",
      "instanceState",
      "decisions",
      "hasMore",
      "nextCursor"
    ],
    "type": "object"
  },
  "AgentResourceBytesDto": {
    "additionalProperties": false,
    "properties": {
      "base64": {
        "format": "byte",
        "maxLength": 13981016,
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json",
          "font/woff",
          "font/woff2",
          "font/ttf",
          "font/otf"
        ],
        "type": "string"
      },
      "name": {
        "description": "Safe ASCII slash-separated path relative to isolated document root; reject absolute/UNC/backslash/traversal/symlink/case-fold collisions.",
        "maxLength": 512,
        "pattern": "^(?!.*\\.\\.)(?:[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}/)*[A-Za-z0-9_-][A-Za-z0-9_.-]{0,127}\\.(png|json|woff|woff2|ttf|otf)$",
        "type": "string"
      },
      "resourceId": {
        "format": "uuid",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "resourceId",
      "name",
      "sha256",
      "size",
      "mimeType",
      "base64"
    ],
    "type": "object"
  },
  "AgentResourceManifestDto": {
    "additionalProperties": false,
    "properties": {
      "mimeType": {
        "enum": [
          "image/png",
          "application/json",
          "font/woff",
          "font/woff2",
          "font/ttf",
          "font/otf"
        ],
        "type": "string"
      },
      "name": {
        "description": "Safe ASCII slash-separated path relative to isolated document root; reject absolute/UNC/backslash/traversal/symlink/case-fold collisions.",
        "maxLength": 512,
        "pattern": "^(?!.*\\.\\.)(?:[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}/)*[A-Za-z0-9_-][A-Za-z0-9_.-]{0,127}\\.(png|json|woff|woff2|ttf|otf)$",
        "type": "string"
      },
      "resourceId": {
        "format": "uuid",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "resourceId",
      "name",
      "sha256",
      "size",
      "mimeType"
    ],
    "type": "object"
  },
  "AgentSuitePolicyDto": {
    "additionalProperties": false,
    "properties": {
      "publishedSha256": {
        "nullable": true,
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "publishedVersionId": {
        "maxLength": 128,
        "nullable": true,
        "type": "string"
      },
      "stopOnFailure": {
        "type": "boolean"
      }
    },
    "required": [
      "stopOnFailure",
      "publishedVersionId",
      "publishedSha256"
    ],
    "type": "object"
  },
  "ApiErrorDetail": {
    "properties": {
      "code": {
        "type": "string"
      },
      "field": {
        "type": "string"
      },
      "message": {
        "type": "string"
      }
    },
    "required": [
      "field",
      "code",
      "message"
    ],
    "type": "object"
  },
  "ApiErrorResponse": {
    "properties": {
      "code": {
        "type": "string"
      },
      "details": {
        "items": {
          "$ref": "#/components/schemas/ApiErrorDetail"
        },
        "type": "array"
      },
      "message": {
        "type": "string"
      },
      "requestId": {
        "format": "uuid",
        "type": "string"
      }
    },
    "required": [
      "code",
      "message",
      "requestId",
      "details"
    ],
    "type": "object"
  },
  "ArtifactDownload": {
    "properties": {
      "artifactId": {
        "type": "string"
      },
      "base64": {
        "type": "string"
      },
      "mimeType": {
        "type": "string"
      },
      "name": {
        "description": "Engine logical artifact name; not a server path.",
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      },
      "uploaded": {
        "type": "boolean"
      }
    },
    "required": [
      "artifactId",
      "name",
      "sha256",
      "size",
      "mimeType",
      "uploaded",
      "base64"
    ],
    "type": "object"
  },
  "ArtifactInput": {
    "properties": {
      "artifactId": {
        "description": "Server issued ID from run.artifacts; never a filesystem path.",
        "type": "string"
      },
      "base64": {
        "description": "Base64 bytes, maximum decoded 10 MiB; total run maximum 64 MiB.",
        "type": "string"
      },
      "mimeType": {
        "enum": [
          "image/png",
          "application/json"
        ],
        "type": "string"
      },
      "sha256": {
        "type": "string"
      }
    },
    "required": [
      "artifactId",
      "sha256",
      "mimeType",
      "base64"
    ],
    "type": "object"
  },
  "ArtifactResponse": {
    "properties": {
      "artifactId": {
        "type": "string"
      },
      "mimeType": {
        "type": "string"
      },
      "name": {
        "description": "Engine logical artifact name; not a server path.",
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "size": {
        "maximum": 10485760,
        "minimum": 0,
        "type": "integer"
      },
      "uploaded": {
        "type": "boolean"
      }
    },
    "required": [
      "artifactId",
      "name",
      "sha256",
      "size",
      "mimeType",
      "uploaded"
    ],
    "type": "object"
  },
  "AuditPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/AuditResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "AuditResponse": {
    "properties": {
      "action": {
        "type": "string"
      },
      "actorId": {
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "resourceId": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "actorId",
      "action",
      "resourceId",
      "createdAt"
    ],
    "type": "object"
  },
  "BaselineApprovalInput": {
    "properties": {
      "expectedRevision": {
        "minimum": 0,
        "type": "number"
      },
      "reason": {
        "type": "string"
      }
    },
    "required": [
      "expectedRevision",
      "reason"
    ],
    "type": "object"
  },
  "BaselineCandidateInput": {
    "properties": {
      "reportArtifactId": {
        "type": "string"
      },
      "runId": {
        "type": "string"
      }
    },
    "required": [
      "runId",
      "reportArtifactId"
    ],
    "type": "object"
  },
  "BaselineInput": {
    "properties": {
      "baselineRunId": {
        "type": "string"
      }
    },
    "required": [
      "baselineRunId"
    ],
    "type": "object"
  },
  "ChangedNode": {
    "properties": {
      "current": {
        "type": "string"
      },
      "nodeId": {
        "type": "string"
      },
      "previous": {
        "type": "string"
      }
    },
    "required": [
      "nodeId",
      "previous",
      "current"
    ],
    "type": "object"
  },
  "ComparisonResponse": {
    "properties": {
      "baselineOutcome": {
        "nullable": true,
        "type": "string"
      },
      "baselineRunId": {
        "nullable": true,
        "type": "string"
      },
      "changedNodes": {
        "items": {
          "$ref": "#/components/schemas/ChangedNode"
        },
        "type": "array"
      },
      "classification": {
        "enum": [
          "incomparable",
          "regression",
          "improvement",
          "unchanged",
          "changed"
        ],
        "type": "string"
      },
      "comparable": {
        "type": "boolean"
      },
      "currentOutcome": {
        "nullable": true,
        "type": "string"
      },
      "reason": {
        "type": "string"
      },
      "runId": {
        "type": "string"
      }
    },
    "required": [
      "runId",
      "baselineRunId",
      "comparable",
      "reason",
      "classification",
      "currentOutcome",
      "baselineOutcome",
      "changedNodes"
    ],
    "type": "object"
  },
  "DependencyPin": {
    "properties": {
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "versionId": {
        "type": "string"
      }
    },
    "required": [
      "versionId",
      "sha256"
    ],
    "type": "object"
  },
  "DesignBaselineHistory": {
    "properties": {
      "pending": {
        "items": {
          "$ref": "#/components/schemas/DesignCandidateResponse"
        },
        "type": "array"
      },
      "versions": {
        "items": {
          "$ref": "#/components/schemas/DesignVersionResponse"
        },
        "type": "array"
      }
    },
    "required": [
      "versions",
      "pending"
    ],
    "type": "object"
  },
  "DesignCandidateResponse": {
    "properties": {
      "baselineKey": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "imageArtifactId": {
        "type": "string"
      },
      "imageSha256": {
        "type": "string"
      },
      "nodeId": {
        "type": "string"
      },
      "profileHash": {
        "type": "string"
      },
      "referenceHash": {
        "type": "string"
      },
      "reportArtifactId": {
        "type": "string"
      },
      "reportSha256": {
        "type": "string"
      },
      "runId": {
        "type": "string"
      },
      "submittedAt": {
        "type": "string"
      },
      "submittedBy": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "baselineKey",
      "runId",
      "nodeId",
      "reportArtifactId",
      "reportSha256",
      "imageArtifactId",
      "imageSha256",
      "profileHash",
      "referenceHash",
      "submittedBy",
      "submittedAt"
    ],
    "type": "object"
  },
  "DesignVersionResponse": {
    "properties": {
      "approvedAt": {
        "type": "string"
      },
      "approvedBy": {
        "type": "string"
      },
      "baselineKey": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "imageArtifactId": {
        "type": "string"
      },
      "imageSha256": {
        "type": "string"
      },
      "nodeId": {
        "type": "string"
      },
      "profileHash": {
        "type": "string"
      },
      "reason": {
        "type": "string"
      },
      "referenceHash": {
        "type": "string"
      },
      "reportArtifactId": {
        "type": "string"
      },
      "reportSha256": {
        "type": "string"
      },
      "revision": {
        "type": "number"
      },
      "runId": {
        "type": "string"
      },
      "submittedAt": {
        "type": "string"
      },
      "submittedBy": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "baselineKey",
      "runId",
      "nodeId",
      "reportArtifactId",
      "reportSha256",
      "imageArtifactId",
      "imageSha256",
      "profileHash",
      "referenceHash",
      "submittedBy",
      "submittedAt",
      "revision",
      "approvedBy",
      "approvedAt",
      "reason"
    ],
    "type": "object"
  },
  "DesktopExchangeInput": {
    "properties": {
      "code": {
        "type": "string"
      },
      "redirectUri": {
        "type": "string"
      },
      "verifier": {
        "type": "string"
      }
    },
    "required": [
      "code",
      "verifier",
      "redirectUri"
    ],
    "type": "object"
  },
  "DesktopSessionResponse": {
    "properties": {
      "expiresAt": {
        "format": "date-time",
        "type": "string"
      },
      "token": {
        "type": "string"
      }
    },
    "required": [
      "token",
      "expiresAt"
    ],
    "type": "object"
  },
  "DraftInput": {
    "properties": {
      "dependencies": {
        "items": {
          "$ref": "#/components/schemas/DependencyPin"
        },
        "maxItems": 100,
        "type": "array"
      },
      "packageId": {
        "type": "string"
      },
      "title": {
        "type": "string"
      },
      "xml": {
        "description": "Opaque Engine Blueprint XML. Validation does not execute it.",
        "type": "string"
      }
    },
    "required": [
      "packageId",
      "title",
      "xml",
      "dependencies"
    ],
    "type": "object"
  },
  "DraftPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/DraftResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "DraftResponse": {
    "properties": {
      "authorId": {
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "dependencies": {
        "items": {
          "$ref": "#/components/schemas/DependencyPin"
        },
        "type": "array"
      },
      "id": {
        "type": "string"
      },
      "packageId": {
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "reviewerId": {
        "nullable": true,
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "state": {
        "enum": [
          "draft",
          "reviewed",
          "published"
        ],
        "type": "string"
      },
      "title": {
        "type": "string"
      },
      "xml": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "projectId",
      "packageId",
      "title",
      "xml",
      "sha256",
      "dependencies",
      "authorId",
      "state",
      "reviewerId",
      "createdAt"
    ],
    "type": "object"
  },
  "EventBatchInput": {
    "properties": {
      "eventsJson": {
        "description": "Opaque Engine event JSON strings. All-or-nothing validation/append.",
        "items": {
          "type": "string"
        },
        "maxItems": 100,
        "type": "array"
      }
    },
    "required": [
      "eventsJson"
    ],
    "type": "object"
  },
  "EventsResponse": {
    "properties": {
      "attempt": {
        "type": "integer"
      },
      "engineRunId": {
        "type": "string"
      },
      "eventsJson": {
        "items": {
          "type": "string"
        },
        "type": "array"
      },
      "hasMore": {
        "type": "boolean"
      },
      "nextSequence": {
        "type": "integer"
      },
      "runId": {
        "type": "string"
      },
      "snapshotHash": {
        "type": "string"
      },
      "terminal": {
        "type": "boolean"
      }
    },
    "required": [
      "runId",
      "engineRunId",
      "attempt",
      "snapshotHash",
      "eventsJson",
      "nextSequence",
      "hasMore",
      "terminal"
    ],
    "type": "object"
  },
  "ExecutionCaseRun": {
    "properties": {
      "caseId": {
        "type": "string"
      },
      "runId": {
        "type": "string"
      }
    },
    "required": [
      "caseId",
      "runId"
    ],
    "type": "object"
  },
  "ExecutionInput": {
    "properties": {
      "executionPolicy": {
        "$ref": "#/components/schemas/AgentExecutionPolicyDto"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "suiteVersionId": {
        "nullable": true,
        "type": "string"
      },
      "versionId": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "versionId",
      "suiteVersionId",
      "sha256",
      "executionPolicy"
    ],
    "type": "object"
  },
  "ExecutionPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ExecutionResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ExecutionResponse": {
    "properties": {
      "cancelRequested": {
        "type": "boolean"
      },
      "caseRuns": {
        "items": {
          "$ref": "#/components/schemas/ExecutionCaseRun"
        },
        "type": "array"
      },
      "cases": {
        "items": {
          "$ref": "#/components/schemas/AgentCaseSnapshotDto"
        },
        "type": "array"
      },
      "cleanupState": {
        "enum": [
          "confirmed",
          "unknown",
          "failed"
        ],
        "nullable": true,
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "deadlineAt": {
        "format": "date-time",
        "nullable": true,
        "type": "string"
      },
      "evidenceStatus": {
        "nullable": true,
        "type": "string"
      },
      "fence": {
        "minimum": 1,
        "nullable": true,
        "type": "integer"
      },
      "id": {
        "type": "string"
      },
      "leaseId": {
        "nullable": true,
        "type": "string"
      },
      "operatorRecovery": {
        "allOf": [
          {
            "$ref": "#/components/schemas/AgentOperatorRecoveryDto"
          }
        ],
        "nullable": true,
        "type": "object"
      },
      "projectId": {
        "type": "string"
      },
      "reason": {
        "nullable": true,
        "type": "string"
      },
      "reportedExecutionStatus": {
        "nullable": true,
        "type": "string"
      },
      "resourceKey": {
        "description": "Recovery metadata is visible to qa_manager and system_admin only.",
        "nullable": true,
        "type": "string"
      },
      "state": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "projectId",
      "state",
      "reason",
      "leaseId",
      "resourceKey",
      "fence",
      "cleanupState",
      "operatorRecovery",
      "cancelRequested",
      "reportedExecutionStatus",
      "evidenceStatus",
      "cases",
      "caseRuns",
      "createdAt",
      "deadlineAt"
    ],
    "type": "object"
  },
  "HealthResponse": {
    "properties": {
      "apiVersion": {
        "enum": [
          "v1"
        ],
        "type": "string"
      },
      "client": {
        "enum": [
          "web",
          "app",
          null
        ],
        "nullable": true,
        "type": "string"
      },
      "service": {
        "enum": [
          "automated-qa-checker"
        ],
        "type": "string"
      },
      "status": {
        "enum": [
          "ok"
        ],
        "type": "string"
      }
    },
    "required": [
      "status",
      "service",
      "apiVersion",
      "client"
    ],
    "type": "object"
  },
  "IdentityResponse": {
    "properties": {
      "localMode": {
        "description": "True for the explicitly configured local/test identity mode.",
        "type": "boolean"
      },
      "projects": {
        "items": {
          "$ref": "#/components/schemas/ProjectResponse"
        },
        "type": "array"
      },
      "userId": {
        "type": "string"
      }
    },
    "required": [
      "userId",
      "localMode",
      "projects"
    ],
    "type": "object"
  },
  "LogoutResponse": {
    "properties": {
      "loggedOut": {
        "enum": [
          true
        ],
        "type": "boolean"
      }
    },
    "required": [
      "loggedOut"
    ],
    "type": "object"
  },
  "ManagedMembershipState": {
    "properties": {
      "membershipRevision": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager",
          "system_admin"
        ],
        "nullable": true,
        "type": "string"
      },
      "userId": {
        "type": "string"
      }
    },
    "required": [
      "userId",
      "role",
      "membershipRevision"
    ],
    "type": "object"
  },
  "ManagedMembershipUpdate": {
    "properties": {
      "membershipRevision": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager"
        ],
        "type": "string"
      }
    },
    "required": [
      "role",
      "membershipRevision"
    ],
    "type": "object"
  },
  "ManagedUserCreate": {
    "properties": {
      "displayName": {
        "maxLength": 200,
        "nullable": true,
        "type": "string"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager"
        ],
        "type": "string"
      },
      "userId": {
        "pattern": "^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$",
        "type": "string"
      }
    },
    "required": [
      "userId",
      "displayName",
      "role"
    ],
    "type": "object"
  },
  "ManagedUserPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ManagedUserResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ManagedUserResponse": {
    "properties": {
      "active": {
        "type": "boolean"
      },
      "displayName": {
        "nullable": true,
        "type": "string"
      },
      "membershipRevision": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager",
          "system_admin"
        ],
        "type": "string"
      },
      "userId": {
        "type": "string"
      },
      "userRevision": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "userId",
      "displayName",
      "active",
      "role",
      "userRevision",
      "membershipRevision"
    ],
    "type": "object"
  },
  "ManagedUserUpdate": {
    "properties": {
      "active": {
        "type": "boolean"
      },
      "clearDisplayName": {
        "description": "true clears the display name; mutually exclusive with displayName.",
        "type": "boolean"
      },
      "displayName": {
        "maxLength": 200,
        "type": "string"
      },
      "userRevision": {
        "maximum": 9007199254740991,
        "minimum": 0,
        "type": "integer"
      }
    },
    "required": [
      "userRevision"
    ],
    "type": "object"
  },
  "NotificationPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/NotificationResponse"
        },
        "type": "array"
      }
    },
    "required": [
      "items"
    ],
    "type": "object"
  },
  "NotificationResponse": {
    "properties": {
      "attempts": {
        "type": "integer"
      },
      "createdAt": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "lastError": {
        "nullable": true,
        "type": "string"
      },
      "nextAttemptAt": {
        "type": "string"
      },
      "runId": {
        "type": "string"
      },
      "state": {
        "enum": [
          "pending",
          "sending",
          "retrying",
          "delivery_failed",
          "delivered"
        ],
        "type": "string"
      }
    },
    "required": [
      "id",
      "runId",
      "state",
      "attempts",
      "nextAttemptAt",
      "lastError",
      "createdAt"
    ],
    "type": "object"
  },
  "OperatorRecoveryInput": {
    "properties": {
      "externalSessionsStopped": {
        "enum": [
          true
        ],
        "type": "boolean"
      },
      "fence": {
        "minimum": 1,
        "type": "integer"
      },
      "ownerProcessesStopped": {
        "enum": [
          true
        ],
        "type": "boolean"
      },
      "reason": {
        "maxLength": 2000,
        "minLength": 1,
        "type": "string"
      },
      "requestId": {
        "format": "uuid",
        "type": "string"
      },
      "resourceKey": {
        "type": "string"
      }
    },
    "required": [
      "requestId",
      "resourceKey",
      "fence",
      "reason",
      "ownerProcessesStopped",
      "externalSessionsStopped"
    ],
    "type": "object"
  },
  "OperatorRecoveryResponse": {
    "properties": {
      "executionId": {
        "type": "string"
      },
      "leaseId": {
        "type": "string"
      },
      "recovery": {
        "$ref": "#/components/schemas/AgentOperatorRecoveryDto"
      },
      "resourceKey": {
        "type": "string"
      }
    },
    "required": [
      "executionId",
      "leaseId",
      "resourceKey",
      "recovery"
    ],
    "type": "object"
  },
  "PinInput": {
    "properties": {
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "versionId": {
        "type": "string"
      }
    },
    "required": [
      "versionId",
      "sha256"
    ],
    "type": "object"
  },
  "PinPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/PinResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "PinResponse": {
    "properties": {
      "packageId": {
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "versionId": {
        "type": "string"
      }
    },
    "required": [
      "packageId",
      "versionId",
      "sha256"
    ],
    "type": "object"
  },
  "ProjectContextResponse": {
    "properties": {
      "allowedActions": {
        "description": "Role-level entry hints for these capabilities only. Mutations still enforce current membership, ownership, independent review, revision and runtime compatibility.",
        "items": {
          "enum": [
            "readPublished",
            "pinVersions",
            "publishRuns",
            "requestExecutions",
            "manageSchedules",
            "updateWork",
            "createDrafts",
            "reviewPublish",
            "viewAudit",
            "listMembers"
          ],
          "type": "string"
        },
        "type": "array"
      },
      "engine": {
        "$ref": "#/components/schemas/ProjectEngineContext"
      },
      "projectId": {
        "type": "string"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager",
          "system_admin"
        ],
        "type": "string"
      }
    },
    "required": [
      "projectId",
      "role",
      "allowedActions",
      "engine"
    ],
    "type": "object"
  },
  "ProjectEngineContext": {
    "properties": {
      "archiveSha256": {
        "description": "Installation archive pin metadata only; not a fresh archive verification guarantee. Null when unavailable.",
        "nullable": true,
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "contractSha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "contractVersion": {
        "type": "string"
      },
      "engineVersion": {
        "type": "string"
      }
    },
    "required": [
      "engineVersion",
      "contractVersion",
      "contractSha256",
      "archiveSha256"
    ],
    "type": "object"
  },
  "ProjectMemberPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ProjectMemberResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ProjectMemberResponse": {
    "properties": {
      "displayName": {
        "description": "Null: the current identity store has no display name field.",
        "nullable": true,
        "type": "string"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager",
          "system_admin"
        ],
        "type": "string"
      },
      "userId": {
        "type": "string"
      }
    },
    "required": [
      "userId",
      "displayName",
      "role"
    ],
    "type": "object"
  },
  "ProjectPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ProjectResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ProjectResponse": {
    "properties": {
      "id": {
        "type": "string"
      },
      "name": {
        "type": "string"
      },
      "role": {
        "enum": [
          "viewer",
          "qa_tester",
          "qa_editor",
          "qa_manager",
          "system_admin"
        ],
        "type": "string"
      }
    },
    "required": [
      "id",
      "name",
      "role"
    ],
    "type": "object"
  },
  "PublishInput": {
    "properties": {
      "version": {
        "pattern": "^\\d+\\.\\d+\\.\\d+$",
        "type": "string"
      }
    },
    "required": [
      "version"
    ],
    "type": "object"
  },
  "ResultInput": {
    "properties": {
      "resultJson": {
        "description": "Opaque Engine qa.result/v1 JSON, immutable after acceptance.",
        "type": "string"
      }
    },
    "required": [
      "resultJson"
    ],
    "type": "object"
  },
  "RunInput": {
    "properties": {
      "attempt": {
        "maximum": 1000000,
        "minimum": 1,
        "type": "integer"
      },
      "blueprintJson": {
        "description": "Immutable executed plan.blueprint JSON; Engine CLI recomputes the snapshot and node set.",
        "type": "string"
      },
      "engineRunId": {
        "type": "string"
      },
      "engineVersion": {
        "type": "string"
      },
      "snapshotHash": {
        "pattern": "^sha256:[a-f0-9]{64}$",
        "type": "string"
      },
      "startedEventJson": {
        "description": "Actual Engine run.started JSON; identity and snapshot must match the fields above. Stored as sequence 1.",
        "type": "string"
      },
      "versionId": {
        "type": "string"
      }
    },
    "required": [
      "blueprintJson",
      "engineRunId",
      "attempt",
      "snapshotHash",
      "engineVersion",
      "startedEventJson"
    ],
    "type": "object"
  },
  "RunPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/RunResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "RunResponse": {
    "properties": {
      "artifacts": {
        "items": {
          "$ref": "#/components/schemas/ArtifactResponse"
        },
        "type": "array"
      },
      "attempt": {
        "type": "integer"
      },
      "blueprintJson": {
        "description": "Immutable normalized Engine Blueprint JSON used for this run.",
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "engineRunId": {
        "type": "string"
      },
      "engineVersion": {
        "type": "string"
      },
      "evidenceStatus": {
        "enum": [
          "pending",
          "missing",
          "verified"
        ],
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "lastSequence": {
        "type": "integer"
      },
      "ownerId": {
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "reportedOutcome": {
        "description": "Externally reported Engine outcome; never a server re-execution verdict.",
        "nullable": true,
        "type": "string"
      },
      "resultJson": {
        "nullable": true,
        "type": "string"
      },
      "snapshotHash": {
        "type": "string"
      },
      "terminal": {
        "type": "boolean"
      },
      "versionId": {
        "nullable": true,
        "type": "string"
      },
      "workStatus": {
        "enum": [
          "todo",
          "in_progress",
          "done"
        ],
        "type": "string"
      }
    },
    "required": [
      "blueprintJson",
      "id",
      "projectId",
      "ownerId",
      "engineRunId",
      "attempt",
      "snapshotHash",
      "engineVersion",
      "versionId",
      "lastSequence",
      "terminal",
      "reportedOutcome",
      "evidenceStatus",
      "workStatus",
      "resultJson",
      "artifacts",
      "createdAt"
    ],
    "type": "object"
  },
  "ScheduleEnabledInput": {
    "properties": {
      "enabled": {
        "type": "boolean"
      }
    },
    "required": [
      "enabled"
    ],
    "type": "object"
  },
  "ScheduleInput": {
    "properties": {
      "enabled": {
        "type": "boolean"
      },
      "executionPolicy": {
        "$ref": "#/components/schemas/AgentExecutionPolicyDto"
      },
      "latenessSeconds": {
        "maximum": 86400,
        "minimum": 1,
        "type": "integer"
      },
      "localTime": {
        "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$",
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "suiteVersionId": {
        "nullable": true,
        "type": "string"
      },
      "timezone": {
        "maxLength": 128,
        "type": "string"
      },
      "versionId": {
        "nullable": true,
        "type": "string"
      },
      "weekdays": {
        "items": {
          "type": "number"
        },
        "maxItems": 7,
        "minItems": 1,
        "type": "array"
      }
    },
    "required": [
      "versionId",
      "suiteVersionId",
      "sha256",
      "executionPolicy",
      "timezone",
      "weekdays",
      "localTime",
      "latenessSeconds",
      "enabled"
    ],
    "type": "object"
  },
  "ScheduleOccurrencePage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ScheduleOccurrenceResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ScheduleOccurrenceResponse": {
    "properties": {
      "executionId": {
        "nullable": true,
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "localDate": {
        "type": "string"
      },
      "occurrenceAt": {
        "format": "date-time",
        "nullable": true,
        "type": "string"
      },
      "reason": {
        "nullable": true,
        "type": "string"
      },
      "scheduleId": {
        "type": "string"
      },
      "state": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "scheduleId",
      "localDate",
      "occurrenceAt",
      "state",
      "reason",
      "executionId"
    ],
    "type": "object"
  },
  "SchedulePage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/ScheduleResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "ScheduleResponse": {
    "properties": {
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "createdBy": {
        "type": "string"
      },
      "enabled": {
        "type": "boolean"
      },
      "executionPolicy": {
        "$ref": "#/components/schemas/AgentExecutionPolicyDto"
      },
      "id": {
        "type": "string"
      },
      "lastScannedAt": {
        "format": "date-time",
        "type": "string"
      },
      "latenessSeconds": {
        "maximum": 86400,
        "minimum": 1,
        "type": "integer"
      },
      "localTime": {
        "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$",
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "suiteVersionId": {
        "nullable": true,
        "type": "string"
      },
      "timezone": {
        "maxLength": 128,
        "type": "string"
      },
      "versionId": {
        "nullable": true,
        "type": "string"
      },
      "weekdays": {
        "items": {
          "type": "number"
        },
        "maxItems": 7,
        "minItems": 1,
        "type": "array"
      }
    },
    "required": [
      "versionId",
      "suiteVersionId",
      "sha256",
      "executionPolicy",
      "timezone",
      "weekdays",
      "localTime",
      "latenessSeconds",
      "enabled",
      "id",
      "projectId",
      "createdBy",
      "createdAt",
      "lastScannedAt"
    ],
    "type": "object"
  },
  "SessionResponse": {
    "properties": {
      "csrfToken": {
        "nullable": true,
        "type": "string"
      },
      "localMode": {
        "description": "True for the explicitly configured local/test identity mode.",
        "type": "boolean"
      },
      "projects": {
        "items": {
          "$ref": "#/components/schemas/ProjectResponse"
        },
        "type": "array"
      },
      "userId": {
        "type": "string"
      }
    },
    "required": [
      "userId",
      "localMode",
      "projects",
      "csrfToken"
    ],
    "type": "object"
  },
  "SuiteCase": {
    "properties": {
      "caseId": {
        "type": "string"
      },
      "sha256": {
        "pattern": "^[a-f0-9]{64}$",
        "type": "string"
      },
      "versionId": {
        "type": "string"
      }
    },
    "required": [
      "caseId",
      "versionId",
      "sha256"
    ],
    "type": "object"
  },
  "SuiteDraftInput": {
    "properties": {
      "cases": {
        "items": {
          "$ref": "#/components/schemas/SuiteCase"
        },
        "maxItems": 32,
        "minItems": 1,
        "type": "array"
      },
      "packageId": {
        "type": "string"
      },
      "stopOnFailure": {
        "type": "boolean"
      },
      "title": {
        "maxLength": 200,
        "minLength": 1,
        "type": "string"
      }
    },
    "required": [
      "packageId",
      "title",
      "stopOnFailure",
      "cases"
    ],
    "type": "object"
  },
  "SuiteDraftPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/SuiteDraftResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "SuiteDraftResponse": {
    "properties": {
      "authorId": {
        "type": "string"
      },
      "cases": {
        "items": {
          "$ref": "#/components/schemas/SuiteCase"
        },
        "maxItems": 32,
        "minItems": 1,
        "type": "array"
      },
      "contractVersion": {
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "engineVersion": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "packageId": {
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "reviewerId": {
        "nullable": true,
        "type": "string"
      },
      "state": {
        "enum": [
          "draft",
          "reviewed",
          "published"
        ],
        "type": "string"
      },
      "stopOnFailure": {
        "type": "boolean"
      },
      "title": {
        "maxLength": 200,
        "minLength": 1,
        "type": "string"
      }
    },
    "required": [
      "packageId",
      "title",
      "stopOnFailure",
      "cases",
      "id",
      "projectId",
      "authorId",
      "reviewerId",
      "state",
      "engineVersion",
      "contractVersion",
      "createdAt"
    ],
    "type": "object"
  },
  "SuitePage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/SuiteResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "SuiteResponse": {
    "properties": {
      "authorId": {
        "type": "string"
      },
      "cases": {
        "items": {
          "$ref": "#/components/schemas/SuiteCase"
        },
        "maxItems": 32,
        "minItems": 1,
        "type": "array"
      },
      "contractVersion": {
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "engineVersion": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "packageId": {
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "reviewerId": {
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "stopOnFailure": {
        "type": "boolean"
      },
      "title": {
        "maxLength": 200,
        "minLength": 1,
        "type": "string"
      },
      "version": {
        "type": "string"
      }
    },
    "required": [
      "packageId",
      "title",
      "stopOnFailure",
      "cases",
      "id",
      "projectId",
      "version",
      "sha256",
      "authorId",
      "reviewerId",
      "engineVersion",
      "contractVersion",
      "createdAt"
    ],
    "type": "object"
  },
  "UpgradeDiffResponse": {
    "properties": {
      "dependenciesChanged": {
        "type": "boolean"
      },
      "from": {
        "$ref": "#/components/schemas/VersionResponse"
      },
      "to": {
        "$ref": "#/components/schemas/VersionResponse"
      },
      "xmlChanged": {
        "type": "boolean"
      }
    },
    "required": [
      "from",
      "to",
      "xmlChanged",
      "dependenciesChanged"
    ],
    "type": "object"
  },
  "VersionPage": {
    "properties": {
      "items": {
        "items": {
          "$ref": "#/components/schemas/VersionResponse"
        },
        "type": "array"
      },
      "nextCursor": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "items",
      "nextCursor"
    ],
    "type": "object"
  },
  "VersionResponse": {
    "properties": {
      "blueprintSnapshotHash": {
        "type": "string"
      },
      "createdAt": {
        "format": "date-time",
        "type": "string"
      },
      "dependencies": {
        "items": {
          "$ref": "#/components/schemas/DependencyPin"
        },
        "type": "array"
      },
      "engineVersion": {
        "type": "string"
      },
      "flowSnapshotHash": {
        "type": "string"
      },
      "id": {
        "type": "string"
      },
      "packageId": {
        "type": "string"
      },
      "projectId": {
        "type": "string"
      },
      "sha256": {
        "type": "string"
      },
      "title": {
        "type": "string"
      },
      "version": {
        "type": "string"
      },
      "xml": {
        "type": "string"
      }
    },
    "required": [
      "id",
      "projectId",
      "packageId",
      "version",
      "title",
      "xml",
      "sha256",
      "dependencies",
      "engineVersion",
      "blueprintSnapshotHash",
      "flowSnapshotHash",
      "createdAt"
    ],
    "type": "object"
  },
  "WorkInput": {
    "properties": {
      "assigneeId": {
        "maxLength": 128,
        "nullable": true,
        "type": "string"
      },
      "revision": {
        "minimum": 0,
        "type": "integer"
      },
      "status": {
        "enum": [
          "todo",
          "in_progress",
          "done"
        ],
        "type": "string"
      }
    },
    "required": [
      "status",
      "assigneeId",
      "revision"
    ],
    "type": "object"
  },
  "WorkResponse": {
    "properties": {
      "assigneeId": {
        "maxLength": 128,
        "nullable": true,
        "type": "string"
      },
      "revision": {
        "minimum": 0,
        "type": "integer"
      },
      "runId": {
        "type": "string"
      },
      "status": {
        "enum": [
          "todo",
          "in_progress",
          "done"
        ],
        "type": "string"
      },
      "updatedAt": {
        "nullable": true,
        "type": "string"
      }
    },
    "required": [
      "status",
      "assigneeId",
      "revision",
      "runId",
      "updatedAt"
    ],
    "type": "object"
  }
} as const;
export const responseOperations = [
  {
    "operationId": "claimAgentExecution",
    "method": "POST",
    "path": "/api/v1/agent/claims",
    "schema": "AgentClaimResponseDto"
  },
  {
    "operationId": "releaseAgentInstance",
    "method": "POST",
    "path": "/api/v1/agent/instances/release",
    "schema": "AgentInstanceReleaseResponseDto"
  },
  {
    "operationId": "uploadAgentArtifact",
    "method": "PUT",
    "path": "/api/v1/agent/leases/{leaseId}/artifacts",
    "schema": "AgentArtifactReceiptDto"
  },
  {
    "operationId": "completeAgentExecution",
    "method": "PUT",
    "path": "/api/v1/agent/leases/{leaseId}/complete",
    "schema": "AgentCompleteResponseDto"
  },
  {
    "operationId": "appendAgentDeliveries",
    "method": "POST",
    "path": "/api/v1/agent/leases/{leaseId}/events",
    "schema": "AgentEventsResponseDto"
  },
  {
    "operationId": "heartbeatAgentLease",
    "method": "POST",
    "path": "/api/v1/agent/leases/{leaseId}/heartbeat",
    "schema": "AgentHeartbeatResponseDto"
  },
  {
    "operationId": "recordHistoricalAgentEvidence",
    "method": "POST",
    "path": "/api/v1/agent/leases/{leaseId}/historical-evidence",
    "schema": "AgentHistoricalEvidenceResponseDto"
  },
  {
    "operationId": "downloadAgentResource",
    "method": "GET",
    "path": "/api/v1/agent/leases/{leaseId}/resources/{resourceId}",
    "schema": "AgentResourceBytesDto"
  },
  {
    "operationId": "reconcileAgentInstance",
    "method": "POST",
    "path": "/api/v1/agent/reconcile",
    "schema": "AgentReconcileResponseDto"
  },
  {
    "operationId": "completeOrganizationLogin",
    "method": "GET",
    "path": "/api/v1/auth/callback",
    "schema": ""
  },
  {
    "operationId": "exchangeDesktopLogin",
    "method": "POST",
    "path": "/api/v1/auth/desktop/exchange",
    "schema": "DesktopSessionResponse"
  },
  {
    "operationId": "logoutOrganizationSession",
    "method": "POST",
    "path": "/api/v1/auth/logout",
    "schema": "LogoutResponse"
  },
  {
    "operationId": "getOrganizationSession",
    "method": "GET",
    "path": "/api/v1/auth/session",
    "schema": "SessionResponse"
  },
  {
    "operationId": "startOrganizationLogin",
    "method": "GET",
    "path": "/api/v1/auth/start",
    "schema": ""
  },
  {
    "operationId": "getHealth",
    "method": "GET",
    "path": "/api/v1/health",
    "schema": "HealthResponse"
  },
  {
    "operationId": "getIdentity",
    "method": "GET",
    "path": "/api/v1/me",
    "schema": "IdentityResponse"
  },
  {
    "operationId": "listProjects",
    "method": "GET",
    "path": "/api/v1/projects",
    "schema": "ProjectPage"
  },
  {
    "operationId": "getAdministrationStatus",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/administration",
    "schema": "AdministrationStatus"
  },
  {
    "operationId": "removeManagedMembership",
    "method": "DELETE",
    "path": "/api/v1/projects/{projectId}/administration/members/{userId}",
    "schema": "ManagedMembershipState"
  },
  {
    "operationId": "getManagedMembershipState",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/administration/members/{userId}",
    "schema": "ManagedMembershipState"
  },
  {
    "operationId": "updateManagedMembership",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/administration/members/{userId}",
    "schema": "ManagedUserResponse"
  },
  {
    "operationId": "listManagedProjectUsers",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/administration/users",
    "schema": "ManagedUserPage"
  },
  {
    "operationId": "createManagedProjectUser",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/administration/users",
    "schema": "ManagedUserResponse"
  },
  {
    "operationId": "updateManagedProjectUser",
    "method": "PATCH",
    "path": "/api/v1/projects/{projectId}/administration/users/{userId}",
    "schema": "ManagedUserResponse"
  },
  {
    "operationId": "listProjectAudit",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/audit",
    "schema": "AuditPage"
  },
  {
    "operationId": "getProjectContext",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/context",
    "schema": "ProjectContextResponse"
  },
  {
    "operationId": "getDesignBaselineHistory",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/design-baselines/{baselineKey}",
    "schema": "DesignBaselineHistory"
  },
  {
    "operationId": "submitDesignBaselineCandidate",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/design-baselines/{baselineKey}/candidates",
    "schema": "DesignCandidateResponse"
  },
  {
    "operationId": "approveDesignBaselineCandidate",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/design-baselines/{baselineKey}/candidates/{candidateId}/approval",
    "schema": "DesignVersionResponse"
  },
  {
    "operationId": "listExecutions",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/executions",
    "schema": "ExecutionPage"
  },
  {
    "operationId": "createExecution",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/executions",
    "schema": "ExecutionResponse"
  },
  {
    "operationId": "getExecution",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/executions/{executionId}",
    "schema": "ExecutionResponse"
  },
  {
    "operationId": "cancelExecution",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/executions/{executionId}/cancel",
    "schema": "ExecutionResponse"
  },
  {
    "operationId": "recoverExecution",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/executions/{executionId}/recovery",
    "schema": "OperatorRecoveryResponse"
  },
  {
    "operationId": "listProjectMembers",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/members",
    "schema": "ProjectMemberPage"
  },
  {
    "operationId": "listRegistryDrafts",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/registry/drafts",
    "schema": "DraftPage"
  },
  {
    "operationId": "createRegistryDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/registry/drafts",
    "schema": "DraftResponse"
  },
  {
    "operationId": "publishRegistryDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/registry/drafts/{draftId}/publish",
    "schema": "VersionResponse"
  },
  {
    "operationId": "reviewRegistryDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/registry/drafts/{draftId}/review",
    "schema": "DraftResponse"
  },
  {
    "operationId": "listRegistryPins",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/registry/pins",
    "schema": "PinPage"
  },
  {
    "operationId": "pinRegistryVersion",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/registry/pins",
    "schema": "PinResponse"
  },
  {
    "operationId": "getRegistryUpgradeDiff",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/registry/upgrade-diff",
    "schema": "UpgradeDiffResponse"
  },
  {
    "operationId": "listRegistryVersions",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/registry/versions",
    "schema": "VersionPage"
  },
  {
    "operationId": "getRegistryVersion",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/registry/versions/{versionId}",
    "schema": "VersionResponse"
  },
  {
    "operationId": "listSharedRuns",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs",
    "schema": "RunPage"
  },
  {
    "operationId": "createSharedRun",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/runs",
    "schema": "RunResponse"
  },
  {
    "operationId": "getSharedRun",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}",
    "schema": "RunResponse"
  },
  {
    "operationId": "uploadRunArtifact",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/artifacts",
    "schema": "ArtifactResponse"
  },
  {
    "operationId": "downloadRunArtifact",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/artifacts/{artifactId}",
    "schema": "ArtifactDownload"
  },
  {
    "operationId": "selectRunBaseline",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/baseline",
    "schema": "ComparisonResponse"
  },
  {
    "operationId": "getRunComparison",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/comparison",
    "schema": "ComparisonResponse"
  },
  {
    "operationId": "pollRunEvents",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/events",
    "schema": "EventsResponse"
  },
  {
    "operationId": "appendRunEvents",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/events",
    "schema": "RunResponse"
  },
  {
    "operationId": "listRunNotifications",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/notifications",
    "schema": "NotificationPage"
  },
  {
    "operationId": "enqueueRunNotification",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/notifications",
    "schema": "NotificationResponse"
  },
  {
    "operationId": "putRunResult",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/result",
    "schema": "RunResponse"
  },
  {
    "operationId": "getRunWork",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/work",
    "schema": "WorkResponse"
  },
  {
    "operationId": "updateRunWork",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/runs/{runId}/work",
    "schema": "WorkResponse"
  },
  {
    "operationId": "listSchedules",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/schedules",
    "schema": "SchedulePage"
  },
  {
    "operationId": "createSchedule",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/schedules",
    "schema": "ScheduleResponse"
  },
  {
    "operationId": "setScheduleEnabled",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/schedules/{scheduleId}/enabled",
    "schema": "ScheduleResponse"
  },
  {
    "operationId": "listScheduleOccurrences",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/schedules/{scheduleId}/occurrences",
    "schema": "ScheduleOccurrencePage"
  },
  {
    "operationId": "listSuiteDrafts",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/suites/drafts",
    "schema": "SuiteDraftPage"
  },
  {
    "operationId": "createSuiteDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/suites/drafts",
    "schema": "SuiteDraftResponse"
  },
  {
    "operationId": "publishSuiteDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/suites/drafts/{draftId}/publish",
    "schema": "SuiteResponse"
  },
  {
    "operationId": "reviewSuiteDraft",
    "method": "POST",
    "path": "/api/v1/projects/{projectId}/suites/drafts/{draftId}/review",
    "schema": "SuiteDraftResponse"
  },
  {
    "operationId": "listSuitePins",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/suites/pins",
    "schema": "PinPage"
  },
  {
    "operationId": "pinSuite",
    "method": "PUT",
    "path": "/api/v1/projects/{projectId}/suites/pins",
    "schema": "PinResponse"
  },
  {
    "operationId": "listSuites",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/suites/versions",
    "schema": "SuitePage"
  },
  {
    "operationId": "getSuite",
    "method": "GET",
    "path": "/api/v1/projects/{projectId}/suites/versions/{versionId}",
    "schema": "SuiteResponse"
  }
] as const;
