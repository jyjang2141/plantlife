# Plant Life

## Main Objective
We are making an iOS app for students in the 2nd-5th grade who are interested in plants, nature, and learning how to care for living things. After using our app, students should be able to identify common plants, describe important facts about them, explain what plants need to survive, and recognize environmental dangers that can affect plant health.

## Features:
* Plant Identification
* Virtual Garden
* Journal
* Classroom

### Plant Identification
The core interaction begins when a student encounters a real plant and takes a picture of it using the app. The student will be prompted through a series of questions to engage their observational skills before the app will reveal the identify of the plant by using an AI model. The app will also provide a short age-appropriate summary with facts about the plant, including what it needs to grow, where it commonly grows, and possible environmental dangers that can affect it.
\
The questions the student will be asked are:
1. What kind of plant is this? (flower, tree, shrub, etc.)
2. Describe the size of the plant
3. What does it look like? (color, shape, texture)
4. Where did you find this plant?
5. What terrain do you think this plant grows in? (desert, sunny, shady)

All of the questions are not required except the last question. All questions are free text except the 5th question about terrains which should be a multiple choice reflecting the three terrains in the game. If the student answers incorrectly, they should be informed why their answer was wrong and why the plant needs to be in a different terrain before being reprompted about which terrain is appropriate.

### Virtual Garden
Once the plant is identified, the user goes through a planting sequence to add the plant to the virtual garden. The planting sequence will include digging and watering. The student will be able to care for the plant over time and record observations of the plant growth in their journal. The virtual garden will be separated into three different terrains: desert bed, sunny bed, and shady corner. Every bed will contain 9 plants at maximum.

The plants will grow over time when cared for and require maintanence tasks like watering. If they are not cared for, they should wilt and eventually die. The timing of the care will be on a slighly expedited schedule compared to real time. For example, watering will be expected to be done every 6-48 hours, depending on the bed of the plant. Wilting will occur immediately after the missed watering. The plant should die if not cared for in 3 days (72 hours). If the plant is overwatered, it can also die. The amount of water it can withstand will be dependent on the bed the plant is in.

There will also be bugs the user can invite to their plant. Some bugs will hurt the plant like catepillars and some will help like ladybugs. The function of each bug should not be explained, rather they should be learned. When the bugs are tapped, they will describe how they affect the plant. Every bug should be able to be dragged away.

When a plant dies, the plant will not be able to be revived. The dead plant will remain in the garden until the student removes it. A message will show under the dead plant, explaining why it died.

### Journal
The journal will be available per plant and provides a space for the student to write about their observations. Each entry should be timestamped so the student will be able to see progress over time. 

### Tutorial
When a user first opens the app, they will be taken through a tutorial that covers the app's main features, like how to plant a new plant and how to add bugs to plants. It should be foolproof so that the user must go through a specific sequence and can not disrupt it. 

### Classroom Mode
Students will be able to join a class with a class code. In the classroom, students are able to bring a plant to the garden to be viewed by their peers. There will also be a class timeline documenting important changes to the class plants. Students will also be able to write their own posts.

### Sounds
There will be a slight ambience in the app, dependent on which bed the user currently is at. Bugs will also have appropriate sounds, which can be heard when tapped or dragged.

## Visual Design
The app will be playful and engaging for a younger audience. Common plants will have a built-in icon that will display in the virtual garden. There will be icons for the following plants at these stages: sprout, seedling, vegetating, budding, flowering, and ripening. Each plant will only have the stages that make sense for that type of plant. All other plants will resort to a default plant icon with the basic stages including sprout, seedling and vegetating. If the plant identification confirms the plant flowers, the default plant will also have budding and flowering stages, drawn in the flower color reported for the photographed plant.

Flowering plants (rose, tulip, poppy, orchid, daisy, and default plants that flower) will be drawn in the flower color of the plant the student photographed, falling back to a classic color if the color is unknown.

Trees will have a ripening stage showing their seeds: acorns (oak), helicopter seeds (maple), pinecones (pine), and coconuts (coconut palm). Only the maple will have a flowering stage.

Wilting plants will be shown by drooping, tilting, and fading the plant's current icon. Dead plants will use one shared withered icon.

The following plants will have a built-in icon:
* Plants
    * Daisy
    * Sunflower
    * Cactus
    * Tulip
    * Rose
    * Poppy
    * Orchid
* Vegetables/Fruits
    * Corn
    * Tomato
    * Cucumber
    * Pumpkin
    * Strawberries
* Trees
    * Oak
    * Maple
    * Pine
    * Coconut Palm
* Other
    * Fern
    * Grass
    * Succulent
    * Basil
    * Bush

## Data Storage
The app will not store any GPS information nor will it track location. The app will save app data onto the device, such as what plants they have identified and are growing in their garden.