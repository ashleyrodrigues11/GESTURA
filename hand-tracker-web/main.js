const video = document.getElementById("webcam");
const canvasElement = document.getElementById("output_canvas");
const canvasCtx = canvasElement.getContext("2d");
const enableWebcamButton = document.getElementById("webcamButton");
const loadingIndicator = document.getElementById("loading");
const permissionRequest = document.getElementById("permission-request");
const statusText = document.getElementById("status-text");
const pulseDot = document.querySelector(".pulse-dot");
const predictionText = document.getElementById("prediction-text");

// Data Collection Elements
const labelInput = document.getElementById("label-input");
const recordBtn = document.getElementById("record-btn");
const recordJsonBtn = document.getElementById("record-json-btn");
const cancelBtn = document.getElementById("cancel-btn");
const downloadBtn = document.getElementById("download-btn");
const collectionStatus = document.getElementById("collection-status");

// Custom AI Model state
let gestureModel = null;
let gestureClasses = [];

// Data Collection State
let isRecording = false;
let recordingMode = 'csv'; // 'csv' or 'json'
let recordedFrames = 0;
const targetFrames = 200;
let currentLabel = "";

// Generate 225-feature Header: 33 Pose + 21 Left Hand + 21 Right Hand (* 3 dims)
let csvHeader = "label";
for (let i = 0; i < 33; i++) csvHeader += `,Px${i},Py${i},Pz${i}`;
for (let i = 0; i < 21; i++) csvHeader += `,Lx${i},Ly${i},Lz${i}`;
for (let i = 0; i < 21; i++) csvHeader += `,Rx${i},Ry${i},Rz${i}`;
let collectedDataCsv = csvHeader + "\n";
let collectedDataJson = {}; 

// --- 0. Data Collection Logic ---
recordBtn.addEventListener("click", () => {
  const label = labelInput.value.trim().toUpperCase();
  if (label.length === 0 || !label.match(/^[A-Z0-9_ ]+$/i)) {
      alert("For CSV training, please enter a valid word or phrase (A-Z, 0-9, spaces, _ allowed)!");
      return;
  }
  
  currentLabel = label;
  isRecording = true;
  recordingMode = 'csv';
  recordedFrames = 0;
  labelInput.disabled = true;
  recordBtn.style.display = "none";
  recordJsonBtn.style.display = "none";
  cancelBtn.style.display = "inline-block";
  downloadBtn.disabled = true;
  
  collectionStatus.style.color = "#f97316"; 
  collectionStatus.innerText = `Waiting for your body to record static CSV '${currentLabel}' (${recordedFrames}/${targetFrames})...`;
});

recordJsonBtn.addEventListener("click", () => {
  const label = labelInput.value.trim().toUpperCase();
  if (label.length === 0) {
      alert("Please enter a word or sign name (e.g. THANK_YOU)!");
      return;
  }
  
  currentLabel = label;
  if (!collectedDataJson[currentLabel]) {
      collectedDataJson[currentLabel] = [];
  }
  
  isRecording = true;
  recordingMode = 'json';
  recordedFrames = 0;
  labelInput.disabled = true;
  recordBtn.style.display = "none";
  recordJsonBtn.style.display = "none";
  cancelBtn.style.display = "inline-block";
  downloadBtn.disabled = true;
  
  collectionStatus.style.color = "#f97316"; 
  collectionStatus.innerText = `Waiting to record JSON Sequence for '${currentLabel}' (${recordedFrames}/${targetFrames})...`;
});

cancelBtn.addEventListener("click", () => {
    isRecording = false;
    labelInput.disabled = false;
    recordBtn.style.display = "inline-block";
    recordJsonBtn.style.display = "inline-block";
    cancelBtn.style.display = "none";
    collectionStatus.style.color = "#fca5a5"; 
    collectionStatus.innerText = `Recording cancelled.`;
    
    if (collectedDataCsv.split("\n").length > 2 || Object.keys(collectedDataJson).length > 0) {
        downloadBtn.disabled = false;
    }
});

downloadBtn.addEventListener("click", () => {
    // Download CSV if there's data
    if (collectedDataCsv.split("\n").length > 2) {
        const csvBlob = new Blob([collectedDataCsv], { type: 'text/csv;charset=utf-8;' });
        const csvUrl = URL.createObjectURL(csvBlob);
        const csvLink = document.createElement("a");
        csvLink.href = csvUrl;
        csvLink.download = "holistic_dataset.csv";
        document.body.appendChild(csvLink);
        csvLink.click();
        document.body.removeChild(csvLink);
    }
    
    // Download JSON if there's data
    if (Object.keys(collectedDataJson).length > 0) {
        const jsonStr = JSON.stringify(collectedDataJson, null, 2);
        const jsonBlob = new Blob([jsonStr], { type: 'application/json' });
        const jsonUrl = URL.createObjectURL(jsonBlob);
        const jsonLink = document.createElement("a");
        jsonLink.href = jsonUrl;
        jsonLink.download = "gesture_sequences.json";
        document.body.appendChild(jsonLink);
        jsonLink.click();
        document.body.removeChild(jsonLink);
    }
});

// --- 1. Load the Custom AI Model ---
async function loadGestureModel() {
    try {
        const response = await fetch('/tfjs_model/weights.json');
        if (response.ok) {
            gestureModel = await response.json();
            gestureClasses = gestureModel.classes;
            console.log("Custom gesture model loaded successfully!", gestureClasses);
        } else {
            console.log("No custom model found at /tfjs_model/weights.json. Please train one first!");
        }
    } catch (e) {
        console.log("Error loading custom model.", e);
    }
}
loadGestureModel();

// --- 2. Neural Network Inference Logic ---
function predictNeuralNetwork(features) {
    if (!gestureModel || gestureClasses.length === 0) return "?";
    
    if (gestureModel.layers.length > 0 && gestureModel.layers[0].weights.length !== features.length) {
        return "⚠️ RETRAIN MODEL ⚠️";
    }
    
    let activations = features;
    
    // Feed-forward through all layers
    for (const layer of gestureModel.layers) {
        if (layer.type === "Dense") {
            const next_activations = new Array(layer.units).fill(0);
            
            for (let i = 0; i < layer.units; i++) {
                let sum = layer.biases[i];
                for (let j = 0; j < activations.length; j++) {
                    sum += activations[j] * layer.weights[j][i];
                }
                
                if (layer.activation === "relu") {
                    next_activations[i] = Math.max(0, sum);
                } else if (layer.activation === "softmax") {
                    next_activations[i] = sum; 
                } else {
                    next_activations[i] = sum; 
                }
            }
            
            if (layer.activation === "softmax") {
                let maxVal = -Infinity;
                for (let i = 0; i < next_activations.length; i++) {
                    if (next_activations[i] > maxVal) maxVal = next_activations[i];
                }
                
                let sumExp = 0;
                for (let i = 0; i < next_activations.length; i++) {
                    next_activations[i] = Math.exp(next_activations[i] - maxVal);
                    sumExp += next_activations[i];
                }
                
                for (let i = 0; i < next_activations.length; i++) {
                    next_activations[i] /= sumExp;
                }
            }
            
            activations = next_activations;
        }
    }
    
    // Find highest probability
    let maxProb = -1;
    let maxIdx = -1;
    for (let i = 0; i < activations.length; i++) {
        if (activations[i] > maxProb) {
            maxProb = activations[i];
            maxIdx = i;
        }
    }
    
    // Ensure prediction is fairly confident
    if (maxProb > 0.6) {
        return gestureClasses[maxIdx];
    } else {
        return "?";
    }
}

// --- 3. MediaPipe Pose & Hands Pipeline ---
const pose = new Pose({locateFile: (file) => {
  return `https://cdn.jsdelivr.net/npm/@mediapipe/pose/${file}`;
}});
pose.setOptions({
  modelComplexity: 1, // standard pose complexity
  smoothLandmarks: true,
  minDetectionConfidence: 0.5,
  minTrackingConfidence: 0.5
});

const hands = new Hands({locateFile: (file) => {
  return `https://cdn.jsdelivr.net/npm/@mediapipe/hands/${file}`;
}});
hands.setOptions({
  maxNumHands: 2,
  modelComplexity: 1, // model complexity 1 is much more accurate for hand tracking than 0
  minDetectionConfidence: 0.7,
  minTrackingConfidence: 0.5
});

let combinedResults = {
    poseLandmarks: undefined,
    leftHandLandmarks: undefined,
    rightHandLandmarks: undefined
};

pose.onResults(results => {
    combinedResults.poseLandmarks = results.poseLandmarks;
});

hands.onResults(results => {
    combinedResults.leftHandLandmarks = undefined;
    combinedResults.rightHandLandmarks = undefined;
    if (results.multiHandLandmarks && results.multiHandedness) {
        for (let i = 0; i < results.multiHandLandmarks.length; i++) {
            const classification = results.multiHandedness[i];
            
            // IMPORTANT FIX: In standalone Hands, 'Right' label means the right side of the IMAGE. 
            // In selfie-mode, the right side of the image is actually your PHYSICAL LEFT HAND!
            // The AI model trained on Holistic expects physical 'leftHandLandmarks'.
            if (classification.label === 'Right') {
                combinedResults.leftHandLandmarks = results.multiHandLandmarks[i];
            } else {
                combinedResults.rightHandLandmarks = results.multiHandLandmarks[i];
            }
        }
    }
});

loadingIndicator.classList.remove("active");
permissionRequest.classList.add("active");
statusText.innerText = "Pose & Hands Models loaded. Waiting for camera permissions.";

const hasGetUserMedia = () => !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia);
let lastVideoTime = -1;

if (hasGetUserMedia()) {
  enableWebcamButton.addEventListener("click", () => {
      enableWebcamButton.style.display = "none";
      permissionRequest.classList.remove("active");
      statusText.innerText = "Camera active. Tracking full body and hands...";
      pulseDot.classList.add("active");
      
      const constraints = {
        video: { 
            width: { ideal: 640 }, 
            height: { ideal: 480 },
            frameRate: { ideal: 60, min: 30 }
        }
      };
      
      navigator.mediaDevices.getUserMedia(constraints).then((stream) => {
          video.srcObject = stream;
          video.addEventListener("loadeddata", predictWebcam);
      });
  });
}

async function predictWebcam() {
    if (video.currentTime !== lastVideoTime) {
        lastVideoTime = video.currentTime;
        
        combinedResults.poseLandmarks = undefined;
        combinedResults.leftHandLandmarks = undefined;
        combinedResults.rightHandLandmarks = undefined;
        
        // Execute sequentially to prevent WebGL context locking!
        await pose.send({image: video});
        await hands.send({image: video});
        
        // Pass combined result state down to the original holistic render and collection logic
        onResults(combinedResults);
    }
    // Loop continuously, GPU handles execution speed
    window.requestAnimationFrame(predictWebcam);
}

function onResults(results) {
  try {
  canvasElement.width = video.videoWidth;
  canvasElement.height = video.videoHeight;
  
  canvasCtx.save();
  canvasCtx.clearRect(0, 0, canvasElement.width, canvasElement.height);

  // Draw visualizations
  if (results.poseLandmarks) {
    drawConnectors(canvasCtx, results.poseLandmarks, POSE_CONNECTIONS, {color: '#c084fc', lineWidth: 4});
    drawLandmarks(canvasCtx, results.poseLandmarks, {color: '#38bdf8', lineWidth: 2, radius: 2});
  }
  if (results.leftHandLandmarks) {
    drawConnectors(canvasCtx, results.leftHandLandmarks, HAND_CONNECTIONS, {color: '#c084fc', lineWidth: 5});
    drawLandmarks(canvasCtx, results.leftHandLandmarks, {color: '#38bdf8', lineWidth: 2, radius: 4});
  }
  if (results.rightHandLandmarks) {
    drawConnectors(canvasCtx, results.rightHandLandmarks, HAND_CONNECTIONS, {color: '#c084fc', lineWidth: 5});
    drawLandmarks(canvasCtx, results.rightHandLandmarks, {color: '#38bdf8', lineWidth: 2, radius: 4});
  }

  // Feature Extraction (Goal: 225 Features)
  const featuresRaw = new Array(225).fill(0);
  
  // 1. Pose (99 features), indexed 0 to 98
  if (results.poseLandmarks && results.poseLandmarks.length === 33) {
      // Normalize relative to the hip (landmark 24) to lock the coordinate system
      const root_x = results.poseLandmarks[24].x;
      const root_y = results.poseLandmarks[24].y;
      const root_z = results.poseLandmarks[24].z;
      
      for(let i=0; i<33; i++) {
          featuresRaw[i*3] = results.poseLandmarks[i].x - root_x;
          featuresRaw[i*3+1] = results.poseLandmarks[i].y - root_y;
          featuresRaw[i*3+2] = results.poseLandmarks[i].z - root_z;
      }
  }

  // 2. Left Hand (63 features), indexed 99 to 161
  if (results.leftHandLandmarks && results.leftHandLandmarks.length === 21) {
      const wrist_x = results.leftHandLandmarks[0].x;
      const wrist_y = results.leftHandLandmarks[0].y;
      const wrist_z = results.leftHandLandmarks[0].z;
      for(let i=0; i<21; i++) {
          featuresRaw[99 + i*3] = results.leftHandLandmarks[i].x - wrist_x;
          featuresRaw[99 + i*3 + 1] = results.leftHandLandmarks[i].y - wrist_y;
          featuresRaw[99 + i*3 + 2] = results.leftHandLandmarks[i].z - wrist_z;
      }
  }

  // 3. Right Hand (63 features), indexed 162 to 224
  if (results.rightHandLandmarks && results.rightHandLandmarks.length === 21) {
      const wrist_x = results.rightHandLandmarks[0].x;
      const wrist_y = results.rightHandLandmarks[0].y;
      const wrist_z = results.rightHandLandmarks[0].z;
      for(let i=0; i<21; i++) {
          featuresRaw[162 + i*3] = results.rightHandLandmarks[i].x - wrist_x;
          featuresRaw[162 + i*3 + 1] = results.rightHandLandmarks[i].y - wrist_y;
          featuresRaw[162 + i*3 + 2] = results.rightHandLandmarks[i].z - wrist_z;
      }
  }

  // Data Recording
  if (isRecording) {
      recordedFrames++;
      
      if (recordingMode === 'csv') {
          let csvRow = `${currentLabel}`;
          for (let i = 0; i < featuresRaw.length; i++) {
              csvRow += `,${featuresRaw[i]}`;
          }
          csvRow += "\n";
          collectedDataCsv += csvRow;
          collectionStatus.innerText = `Recording Holistic CSV '${currentLabel}' (${recordedFrames}/${targetFrames})... Hold steady!`;
      } 
      else if (recordingMode === 'json') {
          if (recordedFrames % 5 === 0) {
              const frameCoords = [];
              if (results.poseLandmarks) {
                 for (let i = 0; i < 33; i++) {
                     frameCoords.push({x: results.poseLandmarks[i].x, y: results.poseLandmarks[i].y});
                 }
              }
              collectedDataJson[currentLabel].push(frameCoords);
          }
          collectionStatus.innerText = `Recording JSON Sequence '${currentLabel}' (${recordedFrames}/${targetFrames})...`;
      }
      
      collectionStatus.style.color = "#10b981"; // Green
      
      if (recordedFrames >= targetFrames) {
          isRecording = false;
          labelInput.disabled = false;
          recordBtn.style.display = "inline-block";
          recordJsonBtn.style.display = "inline-block";
          cancelBtn.style.display = "none";
          downloadBtn.disabled = false;
          collectionStatus.style.color = "#38bdf8"; 
          collectionStatus.innerText = `Finished recording '${currentLabel}'! Save the data when ready.`;
      }
  }

  // Live Neural Network Prediction
  const hasHands = (results.leftHandLandmarks && results.leftHandLandmarks.length > 0) || 
                   (results.rightHandLandmarks && results.rightHandLandmarks.length > 0);

  if (gestureModel && gestureClasses.length > 0 && !isRecording && hasHands) {
      const letter = predictNeuralNetwork(featuresRaw);
      predictionText.innerText = letter;
  } else if (isRecording) {
      predictionText.innerText = "REC";
  } else {
      predictionText.innerText = "?";
  }

  canvasCtx.restore();
  } catch(err) {
      if (predictionText) predictionText.innerText = "Error: " + err.message;
      console.error(err);
  }
}
