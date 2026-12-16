let script = `
    // Scene Tracking: Track which scenes have already animated during this session
    let animatedScenes = new Set();
    // Auto-Forward Tracking: Track which auto-forward links have already triggered
    let visitedAutoForwards = new Set();
    window.isAutoTourActive = false;
    window.autoTourVisitedScenes = new Set();
    function isAutoTourSpeedActive() {
      return window.isAutoTourActive === true;
    }
    function getActiveAutoTourSpeedMultiplier() {
      if (!isAutoTourSpeedActive()) return 1.0;
      const rawMultiplier =
        typeof getAutoTourSpeedMultiplier === "function"
          ? getAutoTourSpeedMultiplier()
          : window.autoTourSpeedMultiplier;
      return Number.isFinite(rawMultiplier) && rawMultiplier > 0
        ? rawMultiplier
        : AUTO_TOUR_BASE_SPEED_MULTIPLIER;
    }
    function getAnimatedPlaybackSpeedMultiplier() {
      if (isAutoTourSpeedActive()) {
        return getActiveAutoTourSpeedMultiplier();
      }
      if (
        typeof isSemiAutoExportNavigationMode === "function" &&
        isSemiAutoExportNavigationMode()
      ) {
        return ANIMATED_NAVIGATION_BASE_SPEED_MULTIPLIER;
      }
      return 1.0;
    }
    function getAnimationProgressStep(deltaMs, baseDurationMs) {
      if (!(baseDurationMs > 0)) return 1.0;
      const speedMultiplier = getAnimatedPlaybackSpeedMultiplier();
      if (!(speedMultiplier > 1.0)) return deltaMs / baseDurationMs;
      return deltaMs * Math.min(
        speedMultiplier / baseDurationMs,
        1.0 / AUTO_TOUR_MIN_ANIMATION_MS,
      );
    }
    function getSceneAutoDwellMs(sceneId) {
      const sd = sceneId ? scenesData[sceneId] : null;
      const perScene = sd && Number(sd.autoDwellMs) > 0 ? Number(sd.autoDwellMs) : 0;
      return perScene > 0 ? perScene : AUTO_TOUR_FORWARD_DELAY_MS;
    }
    function getAutoTourForwardDelayMs(sceneId) {
      const baseDelay = getSceneAutoDwellMs(sceneId);
      if (!isAutoTourSpeedActive()) return baseDelay;
      return Math.max(
        AUTO_TOUR_MIN_FORWARD_DELAY_MS,
        Math.round(baseDelay / getActiveAutoTourSpeedMultiplier()),
      );
    }
    function shouldAnimateExportArrivalPlayback() {
      if (window.isAutoTourActive === true) return true;
      if (
        typeof isSemiAutoExportNavigationMode === "function" &&
        isSemiAutoExportNavigationMode()
      ) {
        return true;
      }
      return EXPORT_WAYPOINT_ANIMATION_POLICY === "always";
    }
    function stripSceneTag(raw) {
      const trimmed = typeof raw === "string" ? raw.trim() : "";
      if (!trimmed) return "";
      return trimmed.startsWith("#") ? trimmed.slice(1).trim() : trimmed;
    }
    function formatSceneLabel(sceneId) {
      if (!sceneId) return "";
      const sceneData = scenesData?.[sceneId];
      if (!sceneData) return "";
      const rawLabel = (sceneData.label?.trim() || sceneData.name?.trim() || "");
      if (!rawLabel) return "";
      // Untagged logic: If the label is explicitly 'untagged', show nothing.
      if (rawLabel.toLowerCase().includes("untagged")) return "";
      return stripSceneTag(rawLabel);
    }
    function getPlaybackTerminalView(primary) {
      const endYaw = Number.isFinite(primary?.viewFrame?.yaw)
        ? primary.viewFrame.yaw
        : (Number.isFinite(primary.targetYaw) ? primary.targetYaw : primary.yaw);
      const endPitch = Number.isFinite(primary?.viewFrame?.pitch)
        ? primary.viewFrame.pitch
        : (Number.isFinite(primary.targetPitch)
            ? primary.targetPitch
            : (Number.isFinite(primary.truePitch) ? primary.truePitch : primary.pitch));
      return { yaw: endYaw, pitch: endPitch };
    }
    function getHotspotFocusView(hotspot) {
      if (!hotspot) return null;
      const yaw = Number.isFinite(hotspot?.yaw)
        ? hotspot.yaw
        : (Number.isFinite(hotspot?.viewFrame?.yaw)
            ? hotspot.viewFrame.yaw
            : (Number.isFinite(hotspot?.targetYaw) ? hotspot.targetYaw : null));
      const pitch = Number.isFinite(hotspot?.pitch)
        ? hotspot.pitch
        : (Number.isFinite(hotspot?.truePitch)
            ? hotspot.truePitch
            : (Number.isFinite(hotspot?.viewFrame?.pitch)
                ? hotspot.viewFrame.pitch
                : (Number.isFinite(hotspot?.targetPitch) ? hotspot.targetPitch : null)));
      if (!Number.isFinite(yaw) || !Number.isFinite(pitch)) return null;
      return { yaw, pitch };
    }
    function snapToPlaybackTerminalView(terminalView) {
      window.viewer.lookAt(terminalView.pitch, terminalView.yaw, getCurrentHfov(), false);
    }
    function animateFocusPan(sceneId, startYaw, targetYaw, startPitch, targetPitch, durationMs, onComplete) {
      if (window.viewer.getScene() !== sceneId) return;
      const yawDelta = normalizeYawDelta(startYaw, targetYaw);
      const pitchDelta = targetPitch - startPitch;
      const baseDurationMs = Math.max(1.0, durationMs);
      let progress = 0.0;
      let lastAt = performance.now();
      const tick = now => {
        if (window.viewer.getScene() !== sceneId) {
          waypointRuntime.postArrivalAnimationId = null;
          return;
        }
        const deltaMs = Math.max(0, now - lastAt);
        lastAt = now;
        progress = Math.min(1, progress + getAnimationProgressStep(deltaMs, baseDurationMs));
        const linear = progress;
        const eased = trapezoidal(linear, TRAPEZOID_FACTOR);
        const currentYaw = normalizeYaw(startYaw + yawDelta * eased);
        const currentPitch = startPitch + pitchDelta * eased;
        window.viewer.lookAt(currentPitch, currentYaw, getCurrentHfov(), false);
        if (linear < 1) {
          waypointRuntime.postArrivalAnimationId = requestAnimationFrame(tick);
          return;
        }
        waypointRuntime.postArrivalAnimationId = null;
        if (typeof onComplete === "function") onComplete();
      };
      if (waypointRuntime.postArrivalAnimationId !== null) cancelAnimationFrame(waypointRuntime.postArrivalAnimationId);
      waypointRuntime.postArrivalAnimationId = requestAnimationFrame(tick);
    }
    function animateAutoTourApproach(sceneId, targetYaw, targetPitch, startHfov, endHfov, durationMs, onComplete) {
      if (window.viewer.getScene() !== sceneId) return;
      const startYaw = window.viewer.getYaw();
      const startPitch = window.viewer.getPitch();
      const yawDelta = normalizeYawDelta(startYaw, targetYaw);
      const pitchDelta = targetPitch - startPitch;
      const baseDurationMs = Math.max(1.0, durationMs);
      let progress = 0.0;
      let lastAt = performance.now();
      const tick = now => {
        if (window.viewer.getScene() !== sceneId) {
          waypointRuntime.postArrivalAnimationId = null;
          return;
        }
        const deltaMs = Math.max(0, now - lastAt);
        lastAt = now;
        progress = Math.min(1, progress + getAnimationProgressStep(deltaMs, baseDurationMs));
        const eased = trapezoidal(progress, TRAPEZOID_FACTOR);
        const currentYaw = normalizeYaw(startYaw + yawDelta * eased);
        const currentPitch = startPitch + pitchDelta * eased;
        const currentHfov = startHfov + (endHfov - startHfov) * eased;
        window.viewer.lookAt(currentPitch, currentYaw, currentHfov, false);
        if (progress < 1) {
          waypointRuntime.postArrivalAnimationId = requestAnimationFrame(tick);
          return;
        }
        waypointRuntime.postArrivalAnimationId = null;
        if (typeof onComplete === "function") onComplete();
      };
      if (waypointRuntime.postArrivalAnimationId !== null) cancelAnimationFrame(waypointRuntime.postArrivalAnimationId);
      waypointRuntime.postArrivalAnimationId = requestAnimationFrame(tick);
    }
    // Gaze choreography for one scene: settle on arrival, glance at something
    // worth looking at, then sweep round and down onto the doorway. The field of
    // view never changes; only where the viewer is looking moves.
    function buildAutoTourGazePlan(sceneId, targetView) {
      const startYaw = window.viewer.getYaw();
      const startPitch = window.viewer.getPitch();
      const hasTarget = targetView && Number.isFinite(targetView.yaw) && Number.isFinite(targetView.pitch);
      const doorYaw = hasTarget ? targetView.yaw : startYaw;
      const doorPitch = hasTarget ? targetView.pitch : startPitch;
      const turnDegrees = Math.abs(normalizeYawDelta(startYaw, doorYaw));
      // Small per-scene variation so two rooms do not move in lockstep.
      const seed = sceneId ? sceneId.charCodeAt(0) + sceneId.charCodeAt(sceneId.length - 1) : 7;
      const glanceYaw = normalizeYaw(startYaw + (seed % 2 === 0 ? 26 : -26) + turnDegrees * 0.15);
      const glancePitch = Math.max(-30, Math.min(14, startPitch + (seed % 3 === 0 ? 12 : 8)));
      const settleMs = 220 + (seed % 3) * 90;
      const glanceMs = 800 + (seed % 3) * 100;
      const sweepMs = Math.round(Math.min(1900, Math.max(700, turnDegrees * 16 + 500)));
      return {
        doorYaw,
        doorPitch,
        turnDegrees,
        settleMs,
        glanceMs,
        sweepMs,
        glanceYaw,
        glancePitch,
        startYaw,
        startPitch,
        hfov: getCurrentHfov(),
      };
    }
    function runAutoTourGazePlan(sceneId, plan, onDone) {
      const steps = [
        { yaw: plan.glanceYaw, pitch: plan.glancePitch, ms: plan.glanceMs },
        { yaw: plan.doorYaw, pitch: plan.doorPitch, ms: plan.sweepMs },
      ];
      const runStep = index => {
        if (window.viewer.getScene() !== sceneId) return;
        if (index >= steps.length) {
          if (typeof onDone === "function") onDone();
          return;
        }
        const step = steps[index];
        animateAutoTourApproach(
          sceneId,
          step.yaw,
          step.pitch,
          plan.hfov,
          plan.hfov,
          step.ms,
          () => runStep(index + 1),
        );
      };
      runStep(0);
    }
    function focusSceneOnPreferredHotspot(sceneId, options) {
      if (!sceneId || window.viewer.getScene() !== sceneId) {
        if (typeof options?.onComplete === "function") options.onComplete();
        return false;
      }
      const sceneData = scenesData?.[sceneId];
      if (!sceneData) {
        if (typeof options?.onComplete === "function") options.onComplete();
        return false;
      }
      const preferredTarget = resolvePreferredNavigationTarget(sceneId, sceneData);
      const focusHotspot = preferredTarget?.hotspot ?? null;
      const focusView = getHotspotFocusView(focusHotspot);
      if (!focusView) {
        if (typeof options?.restoreLookingMode === "function") {
          options.restoreLookingMode();
        } else if (options?.restoreLookingMode === true) {
          lookingMode = manualLookingMode;
          updateLookingModeUI();
        }
        if (typeof options?.onComplete === "function") options.onComplete();
        return false;
      }
      if (options?.pauseLookingMode === true) {
        lookingMode = false;
        updateLookingModeUI();
      }
      const currentPitch = typeof window.viewer.getPitch === "function" ? window.viewer.getPitch() : 0;
      const currentYaw = typeof window.viewer.getYaw === "function" ? window.viewer.getYaw() : focusView.yaw;
      const focusDurationMs = Number.isFinite(options?.durationMs) && options.durationMs > 0
        ? options.durationMs
        : 700;
      const completeFocus = () => {
        if (typeof options?.restoreLookingMode === "function") {
          options.restoreLookingMode();
        } else if (options?.restoreLookingMode === true) {
          lookingMode = manualLookingMode;
          updateLookingModeUI();
        }
        if (typeof options?.onComplete === "function") options.onComplete();
      };
      const yawDelta = Math.abs(normalizeYawDelta(currentYaw, focusView.yaw));
      const pitchDelta = Math.abs(focusView.pitch - currentPitch);
      if (yawDelta <= 0.5 && pitchDelta <= 0.5) {
        window.viewer.lookAt(focusView.pitch, focusView.yaw, getCurrentHfov(), false);
        completeFocus();
        return true;
      }
      animateFocusPan(
        sceneId,
        currentYaw,
        focusView.yaw,
        currentPitch,
        focusView.pitch,
        focusDurationMs,
        completeFocus,
      );
      return true;
    }
    function finalizeSceneArrival(sceneId, retries, playbackTarget, isAutoForward, autoForwardAlreadyVisited, forceAutoForward, terminalView) {
      waypointRuntime.animationId = null;
      waypointRuntime.arrivedSceneId = sceneId;
      setSceneHotspotsReadyWithRetry(sceneId, retries);

      const shouldAutoForward = (isAutoForward && !autoForwardAlreadyVisited) || forceAutoForward;
      if (shouldAutoForward) {
        if (forceAutoForward && playbackTarget.fromManifest !== true) {
          const tid = playbackTarget.targetSceneId;
          if (!tid || autoTourVisitedScenes.has(sceneId + ":" + tid)) {
            if (typeof completeTourAndReturnHome === "function") completeTourAndReturnHome();
            return;
          }
          autoTourVisitedScenes.add(sceneId + ":" + tid);
        } else if (forceAutoForward && !playbackTarget.targetSceneId) {
          if (typeof completeTourAndReturnHome === "function") completeTourAndReturnHome();
          return;
        }

        const afKey = sceneId + ":" + playbackTarget.hotspotIndex;
        waypointRuntime.autoForwardTimeoutId = setTimeout(() => {
          if (window.viewer.getScene() !== sceneId) return;
          visitedAutoForwards.add(afKey);
          // Aim at the doorway this link leaves through, not at the arrival pose:
          // the manifest playback target carries the hotspot the viewer should
          // be facing when the walk toward it starts.
          const approachTarget = getHotspotFocusView(playbackTarget.hotspot) || terminalView;
          const gaze = buildAutoTourGazePlan(sceneId, approachTarget);
          runAutoTourGazePlan(sceneId, gaze, () => {
            if (window.viewer.getScene() !== sceneId) return;
            attemptAutoForwardNavigation(sceneId, playbackTarget, 16, terminalView);
          });
        }, getAutoTourForwardDelayMs(sceneId));
      } else {
        resetAutoForwardLoopGuard();
      }

      lookingMode = shouldAutoForward ? false : manualLookingMode;
      updateLookingModeUI();
    }
    
    function animateSceneToPrimaryHotspot(sceneId, retries) {
      if (window.viewer.getScene() !== sceneId) return;
      const sd = scenesData[sceneId];
      const playbackTarget = resolveScenePlaybackHotspot(sceneId, sd);
      if (!playbackTarget) {
        if (typeof completeTourAndReturnHome === "function") completeTourAndReturnHome();
        return;
      }
      const primary = playbackTarget.hotspot;
      const primaryIndex = playbackTarget.hotspotIndex;
      waypointRuntime.arrivedSceneId = null;
      setSceneHotspotsPending(sceneId);
      
      const isAutoForward = playbackTarget.autoForward === true;
      const afKey = sceneId + ":" + primaryIndex;
      const autoForwardAlreadyVisited = isAutoForward && visitedAutoForwards.has(afKey);
      const fallbackTerminalView = getPlaybackTerminalView(primary);
      const arrivalContext =
        pendingArrivalContext?.targetSceneId === sceneId ? pendingArrivalContext : null;
      pendingArrivalContext = null;
      const shouldAnimateArrivalPlayback = shouldAnimateExportArrivalPlayback();
      const shouldAutoForwardWithoutPlayback = isAutoForward && !autoForwardAlreadyVisited;

      if (!shouldAnimateArrivalPlayback) {
        finalizeSceneArrival(
          sceneId,
          retries,
          playbackTarget,
          isAutoForward,
          autoForwardAlreadyVisited,
          false,
          fallbackTerminalView,
        );
        if (!shouldAutoForwardWithoutPlayback) {
          focusSceneOnPreferredHotspot(sceneId, {
            pauseLookingMode: true,
            restoreLookingMode: true,
            durationMs: MANUAL_POST_ARRIVAL_FOCUS_MS,
          });
        }
        return;
      }

      // ANIMATION POLICY: Skip animation if this scene has already animated in this session
      const hasAnimated = animatedScenes.has(sceneId);
      const forceAnimation = window.isAutoTourActive === true;
      
      if (hasAnimated && !forceAnimation) {
        // Scene already animated - show hotspots immediately without animation
        finalizeSceneArrival(
          sceneId,
          retries,
          playbackTarget,
          isAutoForward,
          autoForwardAlreadyVisited,
          forceAnimation,
          fallbackTerminalView,
        );
        const postArrivalHotspot = resolvePostArrivalFocusHotspot(sceneId, sd);
        if (postArrivalHotspot) {
          const postArrivalFocusView = getHotspotFocusView(postArrivalHotspot);
          const currentPitch = typeof window.viewer.getPitch === "function" ? window.viewer.getPitch() : 0;
          const currentYaw = typeof window.viewer.getYaw === "function"
            ? window.viewer.getYaw()
            : (postArrivalFocusView?.yaw ?? postArrivalHotspot.yaw);
          const arrivalReferenceHotspot = arrivalContext
            ? resolveArrivalReferenceHotspot(sceneId, sd, arrivalContext.sourceSceneId)
            : null;
          const startYaw = arrivalReferenceHotspot
            ? normalizeYaw(arrivalReferenceHotspot.hotspot.yaw + 180)
            : currentYaw;
          if (!postArrivalFocusView) {
            return;
          }
          if (arrivalReferenceHotspot) {
            window.viewer.lookAt(currentPitch, startYaw, getCurrentHfov(), false);
          }
          const yawDelta = Math.abs(normalizeYawDelta(startYaw, postArrivalFocusView.yaw));
          const pitchDelta = Math.abs(postArrivalFocusView.pitch - currentPitch);
          if (yawDelta <= 0.5 && pitchDelta <= 0.5) {
            window.viewer.lookAt(postArrivalFocusView.pitch, postArrivalFocusView.yaw, getCurrentHfov(), false);
          } else {
            animateFocusPan(
              sceneId,
              startYaw,
              postArrivalFocusView.yaw,
              currentPitch,
              postArrivalFocusView.pitch,
              700,
              null,
            );
          }
        }
        return;
      }
      
      let durationMs = PAN_MIN_DURATION;
      const startPitch = typeof window.viewer.getPitch === 'function' ? window.viewer.getPitch() : 0;
      const startYaw = typeof window.viewer.getYaw === 'function' ? window.viewer.getYaw() : 0;
      const path = buildPath(primary, startPitch, startYaw);
      const pathInfo = buildSegments(path);
      const terminalView = path.length > 0
        ? path[path.length - 1]
        : fallbackTerminalView;
      animatedScenes.add(sceneId);
      if (!pathInfo.segments.length || pathInfo.total <= 0) {
        finalizeSceneArrival(
          sceneId,
          retries,
          playbackTarget,
          isAutoForward,
          autoForwardAlreadyVisited,
          window.isAutoTourActive === true,
          terminalView,
        );
        return;
      }
      durationMs = Math.min(Math.max((pathInfo.total / PAN_VELOCITY) * 1000.0, PAN_MIN_DURATION), PAN_MAX_DURATION);

      // Surgical: Disable looking mode during animation
      lookingMode = false;
      updateLookingModeUI();
      window.viewer.lookAt(path[0].pitch, path[0].yaw, getCurrentHfov(), false);
      let progress = 0.0;
      let lastAt = performance.now();
      const tick = now => {
        if (window.viewer.getScene() !== sceneId) return;
        const deltaMs = Math.max(0, now - lastAt);
        lastAt = now;
        progress = Math.min(1, progress + getAnimationProgressStep(deltaMs, durationMs));
        const linear = progress;
        const easedProgress = trapezoidal(linear, TRAPEZOID_FACTOR);
        const current = samplePath(pathInfo.segments, pathInfo.total, easedProgress);
        window.viewer.lookAt(current.pitch, current.yaw, getCurrentHfov(), false);
        if (linear < 1) {
          waypointRuntime.animationId = requestAnimationFrame(tick);
          return;
        }
        finalizeSceneArrival(
          sceneId,
          retries,
          playbackTarget,
          isAutoForward,
          autoForwardAlreadyVisited,
          window.isAutoTourActive === true,
          terminalView,
        );
      };
      waypointRuntime.animationId = requestAnimationFrame(tick);
    }
    function renderOrangeHotspot(hotSpotDiv, args) {
      const currentSceneId = window.viewer.getScene();
      const currentSceneData = scenesData[currentSceneId];
      const ownerScene = args.sourceSceneId ?? currentSceneId;
      hotSpotDiv.style.width = "__BASE_SIZE__px"; hotSpotDiv.style.height = "__BASE_SIZE__px";
      hotSpotDiv.style.pointerEvents = "auto";
      hotSpotDiv.style.cursor = "pointer";
      
      const hotspotIndex = args.i ?? 0;
      const ownerHotspot = scenesData?.[ownerScene]?.hotSpots?.[hotspotIndex];
      const ownerSceneData = scenesData?.[ownerScene];
      const isAutoForwardConfig = args.targetIsAutoForward === true;
      const isReturnLink = args.isReturnLink === true || ownerHotspot?.isReturnLink === true;
      const dynamicSequenceEdge = !isReturnLink
        ? resolveSequenceEdgeForVisibleHotspot(ownerScene, ownerSceneData, hotspotIndex)
        : null;
      const dynamicSequenceFromEdge = Number.isFinite(dynamicSequenceEdge?.sequenceNumber)
        ? Math.trunc(dynamicSequenceEdge.sequenceNumber)
        : null;
      const targetSceneNumberFromArgs = Number.isFinite(args.targetSceneNumber) && args.targetSceneNumber > 0
        ? Math.trunc(args.targetSceneNumber)
        : null;
      const targetSceneNumberFromOwner = Number.isFinite(ownerHotspot?.targetSceneNumber) && ownerHotspot.targetSceneNumber > 0
        ? Math.trunc(ownerHotspot.targetSceneNumber)
        : null;
      const targetSceneNumber = targetSceneNumberFromArgs ?? targetSceneNumberFromOwner;
      const sequenceFromArgs = Number.isFinite(args.sequenceNumber) && args.sequenceNumber > 0
        ? Math.trunc(args.sequenceNumber)
        : null;
      const sequenceFromOwner = Number.isFinite(ownerHotspot?.sequenceNumber) && ownerHotspot.sequenceNumber > 0
        ? Math.trunc(ownerHotspot.sequenceNumber)
        : null;
      const resolvedSequenceNumber = dynamicSequenceFromEdge ?? sequenceFromArgs ?? sequenceFromOwner;
      const faceText = isReturnLink ? "R" : (targetSceneNumber !== null ? String(targetSceneNumber) : "");
      const afKey = ownerScene + ":" + hotspotIndex;
      const isAutoForwardExpired = isAutoForwardConfig && visitedAutoForwards.has(afKey);

      // HUB SCENE LOGIC: Auto-forward links in hub scenes are shown as normal buttons
      // Only hide auto-forward in non-hub scenes if NOT expired
      const isHubScene = currentSceneData?.isHubScene === true;
      const isAutoForwardVisual = isAutoForwardConfig && !isHubScene && !isAutoForwardExpired;
      const shouldHideAutoForward = isAutoForwardConfig && !isHubScene && !isAutoForwardExpired;
      
      if (shouldHideAutoForward) {
        hotSpotDiv.style.setProperty("display", "none", "important");
      } else {
        hotSpotDiv.style.removeProperty("display");
      }
      
      const resolvedTargetSceneId = resolveTargetSceneId(args, null);
      hotSpotDiv.dataset.ownerScene = ownerScene;
      const targetSceneForLabel = resolvedTargetSceneId ?? ownerHotspot?.targetSceneId ?? "";
      hotSpotDiv.dataset.targetSceneId = targetSceneForLabel;
      const labelText = formatSceneLabel(targetSceneForLabel);
      hotSpotDiv.dataset.hotspotIndex = String(hotspotIndex);
      hotSpotDiv.dataset.returnLink = isReturnLink ? "true" : "false";
      hotSpotDiv.dataset.sequenceNumber = resolvedSequenceNumber !== null ? String(resolvedSequenceNumber) : "";
      hotSpotDiv.dataset.ready = "false";
      hotSpotDiv.classList.remove("waypoint-ready");
      hotSpotDiv.classList.add("waypoint-pending");
      if (waypointRuntime.arrivedSceneId === ownerScene) {
        hotSpotDiv.dataset.ready = "true";
        hotSpotDiv.classList.remove("waypoint-pending");
        hotSpotDiv.classList.add("waypoint-ready");
      }
      const ns = "http://www.w3.org/2000/svg";
      const bindNavigateHandlers = function(trigger, root) {
        if (!trigger) return;
        trigger.style.pointerEvents = "auto";
        trigger.style.cursor = "pointer";
        if (trigger.__exportNavClickHandler) {
          trigger.removeEventListener("click", trigger.__exportNavClickHandler);
        }
        if (trigger.__exportNavPointerUpHandler) {
          trigger.removeEventListener("pointerup", trigger.__exportNavPointerUpHandler);
        }
        const handleNavigate = function(e) {
          if (typeof stopAutoTour === "function") stopAutoTour();
          if (e && typeof e.stopPropagation === "function") e.stopPropagation();
          if (e && typeof e.preventDefault === "function") e.preventDefault();
          if (typeof root.__navigateNext !== "function") return;
          if (root.__navInFlight === true) return;
          root.__navInFlight = true;
          setTimeout(function() { root.__navInFlight = false; }, 700);
          root.__navigateNext();
        };
        trigger.__exportNavClickHandler = handleNavigate;
        trigger.__exportNavPointerUpHandler = handleNavigate;
        trigger.addEventListener("click", trigger.__exportNavClickHandler);
        trigger.addEventListener("pointerup", trigger.__exportNavPointerUpHandler);
      };
      const svg = document.createElementNS(ns, "svg");
      svg.setAttribute("class", "custom-arrow-svg"); svg.setAttribute("viewBox", "0 0 100 100"); svg.style.overflow = "visible";

      const root = document.createElement("div");
      root.className = "export-hotspot-root" + (isAutoForwardVisual ? " auto-forward" : "");
      if (labelText) {
        const labelEl = document.createElement("div");
        labelEl.className = "export-hotspot-label";
        labelEl.textContent = labelText;
        root.appendChild(labelEl);
      }
      const btn = document.createElement("div");
      btn.className = "export-hotspot-btn";
      const sweep = document.createElement("div");
      sweep.className = "export-hotspot-btn-sweep";
      btn.appendChild(sweep);
      if (faceText) {
        const textEl = document.createElement("span");
        textEl.className = "export-hotspot-face-text" + (isReturnLink ? " is-return" : "");
        textEl.textContent = faceText;
        btn.appendChild(textEl);
      } else {
        const icon = document.createElementNS(ns, "svg");
        icon.setAttribute("class", "export-hotspot-icon");
        icon.setAttribute("viewBox", "0 0 24 24");
        const p = document.createElementNS(ns, "path");
        p.setAttribute("d", "M6 14 L12 8 L18 14");
        icon.appendChild(p);
        btn.appendChild(icon);
      }
      root.appendChild(btn);
      while (hotSpotDiv.firstChild) hotSpotDiv.removeChild(hotSpotDiv.firstChild);
      hotSpotDiv.appendChild(root);
      hotSpotDiv.__navInFlight = false;
      hotSpotDiv.__navigateNext = function(options) { 
        if (isAutoForwardConfig) {
          visitedAutoForwards.add(afKey);
        }
        const sceneData = ownerSceneData;
        if (isReturnLink) {
          navigateToNextScene(
            args,
            null,
            {
              ...options,
              sourceSceneId: ownerScene,
              targetSceneId: resolvedTargetSceneId ?? null,
              sequenceCursorOverride: getCurrentSceneSequenceCursor(ownerScene, sceneData),
            },
          );
          return;
        }
        const sequenceEdge = resolveSequenceEdgeForVisibleHotspot(ownerScene, sceneData, hotspotIndex);
        if (sequenceEdge) {
          navigateToNextScene(
            {...args, sequenceNumber: sequenceEdge.sequenceNumber},
            sequenceEdge.targetSceneId,
            {
              ...options,
              sourceSceneId: ownerScene,
              targetSceneId: sequenceEdge.targetSceneId,
              sequenceCursorOverride: sequenceEdge.sequenceNumber,
            },
          );
          return;
        }
        navigateToNextScene(args, null, options); 
      };
      bindNavigateHandlers(hotSpotDiv, hotSpotDiv);
      bindNavigateHandlers(root, hotSpotDiv);
      bindNavigateHandlers(btn, hotSpotDiv);
    }
`
